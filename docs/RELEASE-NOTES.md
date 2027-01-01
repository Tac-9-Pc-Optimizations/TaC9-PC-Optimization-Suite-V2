# Release Notes

## TaC9 Suite 13.0.31.10

### Personal Settings

- **Windows restore points are optional.** TaC9 still asks Windows to create a restore point. If Windows limits creation to once in 24 hours, System Protection is off or the new point can't be verified, the Suite records a warning and continues.
- **Your TaC9 settings backup is still required.** If the Suite can't save and verify that backup, it stops before changing settings. The backup restores supported settings. It cannot recover deleted files or reinstall removed apps.
- **Windows Search.** When Windows confirms the service is missing, **No** counts as already off. **Yes** explains that the service must be restored. The Suite leaves services alone if it can't verify their identity.
- **Clearer error reports.** Personal Settings lists up to three individual failures and shows the log location when details are shortened.

### What happens after Apply

When Windows settings finish, you still choose **Recommended Debloat** and **Recommended Cleanup** separately. A restore point warning alone no longer skips these choices. If you want a Windows restore point before applying the preset, create one manually in System Protection and confirm it's listed first.

### How to update

The Suite checks for updates on startup. Select **Check for updates** and choose **Yes** to download and install 13.0.31.10. The Suite verifies the update and restarts. For a new installation, [download TaC9 Suite 13.0.31.10 for Windows](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.31.10/TaC9-PC-Optimization-Suite-V3.exe).

### Download verification

The Suite updater checks the signed update manifest. The Windows executable has no Authenticode publisher signature. If Windows Security blocks it, leave it quarantined and report the detection name and Suite version to support.

The executable is 694,101,056 bytes. Its SHA-256 is

`DA9635F64B2941D07D63F56F40B2FB42B5996EE493298463DCA2F1793AAFD049`

## TaC9 Suite 13.0.31.9

### Personal Settings and GPU usage

- **VALORANT No has changed.** Applying this choice turns off the Windows hypervisor, virtualization-based security (VBS) and Memory Integrity after restart where Windows allows it. This reduces protection and may prevent virtual machines and WSL2 from starting.
- **Review before applying.** Neither answer is preselected. The Suite explains the effects before you choose and again at confirmation. Installing the update alone leaves these Windows settings unchanged.
- **Less background rendering.** Decorative 3D globes pause when you switch to another app. Minimizing the Suite hides the web view while active jobs continue.
- **Classic HD keeps its detail.** The title globe runs at 30 FPS. Progress globes retain their 60 FPS target. The splash resolution, textures and anti-aliasing stay the same.

### How to update

On 13.0.31.8, select **Check for updates** to review and approve 13.0.31.9. For a new installation, [download TaC9 Suite 13.0.31.9 for Windows](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.31.9/TaC9-PC-Optimization-Suite-V3.exe). The Suite remains free.

### Before applying Personal Settings

**Yes** keeps the VALORANT compatibility path. It enables supported protections where compatible. Restart and run **VALORANT Checker** to review the result.

**No** previously preserved virtualization settings in 13.0.31.8. Only confirm the new choice if you want the Windows protections listed above turned off. If you rely on them, cancel and use **Individual Tweaks** instead. The Suite leaves BIOS and UEFI settings alone. It skips this change when security policy, firmware locks, drive protection or other checks prevent it. Review the activity log for skipped changes.

The Suite requires a verified Windows restore point before applying Personal Settings. It also saves the prior configuration and attempts to restore the virtualization settings if a write fails partway through. To undo the preset, use **Restore Personal Settings backup** and restart when prompted.

### Rendering and performance

Hidden panels wait to load their globes until you open them. The renderer schedules frames against the animation rate instead of doing work on every display refresh. Actual GPU power and temperature changes vary by system. No temperature reduction is guaranteed.

### Download verification

The Suite updater checks the signed update manifest. The Windows executable has no Authenticode publisher signature. If Windows Security blocks it, leave it quarantined and report the detection name and Suite version to support.

The executable is 694,094,160 bytes. Its SHA-256 is

`71F978EB59DF2A42D3CBE5C4ECD7942DD5FA9EC594A8DEF8AD05A627BC998C58`

## TaC9 Suite 13.0.31.8

### Classic is back

- **Classic HD** brings back the black, blue and gold design, the animated honey globe and a sharper desktop icon with larger lettering.
- **Still have a Christmas coupon?** On the PC that opened the present, choose Home → My Christmas coupon. Share your code only in a private TaC9 Discord support ticket.
- **MW4 Network Test** adds Watch COD launch and Copy report. See what changes when the game starts and share the results with support.
- **Update controls** let you review future Suite updates before installing. Bundled tools ask separately.

### How to update

Close and reopen the previous release to start the update. For a fresh install, [download TaC9 Suite 13.0.31.8 for Windows](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.31.8/TaC9-PC-Optimization-Suite-V3.exe). The Suite is free and needs no license key. Starting with this release, the Suite checks for updates at launch. Select **Check for updates** to review and approve a new version.

If you previously selected Christmas manually, choose **Home → Theme → Classic** and reopen the Suite to see the classic startup.

### Your original Christmas ticket

**My Christmas coupon** retrieves your existing Round 2 prize and personal code over the internet. It works even if you cleared the Suite’s local data, provided the service can still identify the original PC. A redeemed ticket stays redeemed. This release offers no new draws. If you changed PCs, contact TaC9 support privately.

### Gaming Network Diagnostics

Open **MW4 Network Test → Gaming Network Diagnostics**. Select **Watch COD launch** before starting the game. The Suite compares the initial result with a second check when COD uses UDP 3074. **Copy report** puts the diagnostic details on your clipboard for private support.

**Test short lease** is a separate, optional router action. It requests a 300-second forwarding rule and attempts to remove it right away. Only use it on a network you manage. Check your router if it ignores the time limit or removal fails.

### Personal Settings and installation

Personal Settings keeps your existing Defender sample submission preference. Choosing **No** for VALORANT preserves your virtualization and Memory Integrity settings. The installer also asks before installing a missing WebView2 runtime.

### Download verification

If Windows Security blocks a download, leave it quarantined and share the exact detection name and Suite version with TaC9 support. The updater verifies the signed manifest. The Windows executable does not have an Authenticode publisher signature.

The executable is 694,084,656 bytes. Its SHA-256 is

`37AD7BED41C1D0FF375394EE67AC4B14325B8302B171251E5715C25AF770AD81`

## TaC9 Suite 13.0.31.7

### Gaming Network Diagnostics

You can now check whether a busy internet connection adds delay while you play. Open **MW4 Network Test** and select **Gaming Network Diagnostics**. The panel is also available from **Network diagnostics** after TaC9 Personal Settings finishes.

**Choose the test that matches your question:**

- **Is my game connecting correctly?** In the MW4 lobby, select **Run diagnostics**. The Suite checks router discovery, the UDP 3074 port used by MW4, response times, missed replies and network adapter errors. It also compares supported adapter settings with your saved TaC9 profile when available. This check does not change any settings.
- **Does my connection slow down under load?** Pause games and streams first. **Bufferbloat test** starts immediately and can use several GB of data. The built-in LibreSpeed test selects a server, measures your connection at idle and during downloads and uploads, then shows the results in the Suite. No browser or separate installation is required. Select **Stop sampling** to end the test early.

### Reading the results

Compare **Change vs idle** for download and upload. For example, **+20 ms** during upload means replies took 20 milliseconds longer while sending data. The test measures your router and public internet targets, not the MW4 game server. A missed reply alone does not establish that the game lost packets.

### Optional MW4 repairs

Use these only on a trusted home network you manage. Close the game first. Each action requires confirmation.

- **Fix discovery** refreshes Windows router discovery if it is using the wrong network path. It does not forward a port.
- **Repair UDP 3074** can forward incoming game traffic to this PC. The rule may remain after you close MW4.
- **Undo** removes only the forwarding rule created by this tool.

Neither test runs a repair automatically. After a repair, reopen MW4 and check the NAT type in the lobby.

### How to update

Close and reopen TaC9 Suite to start the normal update check. You do not need to reinstall Windows or reapply Personal Settings.

### Download integrity

For a fresh install, [download TaC9 Suite 13.0.31.7 for Windows](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.31.7/TaC9-PC-Optimization-Suite-V3.exe). The executable is 681,627,216 bytes. Its SHA-256 is `50053F11190E5D8998DC2AD672AD1C65A83407CA8F99CA46486B3AC62EB2936D`.

## TaC9 Suite 13.0.31.6

### Windows Repair recognizes TaC9 OS

- On **TaC9 OS**, Windows Repair opens **Diagnostics** first. DISM RestoreHealth, SFC Scannow and the combined repair are under **Advanced repairs**. You must acknowledge that repairs can replace customized files before continuing.
- On **standard Windows**, the existing repair options appear first. You can switch to Diagnostics at any time.
- The Suite checks for matching setup files from TaC9 OS installations. Installing the Suite or applying Personal Settings alone does not identify a PC as TaC9 OS. Partial or unreadable setup files trigger the extra precautions. If all identifying files have been removed, the Suite shows the standard Windows layout.

### Check Windows without running a repair

- **Quick check** uses DISM CheckHealth to read existing corruption flags. It does not scan for new problems.
- **Component scan** uses DISM ScanHealth to look for corruption in the Windows component store.
- **System file check** uses SFC VerifyOnly to check protected files without replacing them.

Each check includes **View source**. A finding never starts a repair automatically. If the Suite cannot verify the result, review the Windows logs before deciding what to do.

### Recovery and cleanup

Open System Protection to create a restore point, start the Windows System Restore wizard or review the backup in Personal Settings. Windows recovery tools must be available on your installation.

DISM component cleanup stays out of Recommended Cleanup. On TaC9 OS and unverified installations, selecting it in Deep Cleanup also requires a separate acknowledgment. Back up important files before servicing Windows.

### Download integrity

For a fresh install, [download TaC9 Suite 13.0.31.6 for Windows](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.31.6/TaC9-PC-Optimization-Suite-V3.exe). The executable is 677,495,072 bytes. Its SHA-256 is `B58CA674BBDFB8FE536ECDD86719B027662D7D1953487BE6545B64395C5E36F7`.

## TaC9 Suite 13.0.31.5

### Personal Settings

- Answer three Yes/No questions about Windows Search indexing, VALORANT and Xbox or Game Pass. Open **What this does** to review the changes before you apply them.
- Personal Settings now verifies a new Windows restore point before applying changes. If Windows can’t create or verify one, the Suite stops and shows you how to turn on System Protection.
- After the Windows settings step, choose **Recommended Debloat** and **Recommended Cleanup** separately. Run either, both or neither. Both are skipped if you leave the prompt unanswered for 15 minutes.
- When you select Xbox or Game Pass, Recommended Cleanup keeps shared caches, temporary files and the Recycle Bin.

### Individual Tweaks and readability

- Find any of the 34 tweaks by category or search. Each row explains what changes and shows the current status. **Registry values** and **View Source** are still available.
- Open the status menu to apply a tweak, reset it to the Windows default or restore a saved original when available.
- Larger text across the Suite makes descriptions, menus and controls easier to read. The Optimization Suite groups related tools together.

### Before you make changes

The Suite asks you to confirm you know how to recover Windows. Individual Tweaks has its own **Use at your own risk** notice and does not create a restore point automatically. Back up important files first. System Restore cannot recover files permanently deleted by Cleanup. Removed apps may need to be reinstalled.

Your existing Christmas Round 2 ticket stays available on Home. This update does not give you another pick.

### Download integrity

For a fresh install, [download TaC9 Suite 13.0.31.5 for Windows](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.31.5/TaC9-PC-Optimization-Suite-V3.exe). The executable is 677,478,864 bytes. Its SHA-256 is `9073AF5CEF6BEFCF4C90548494EF410E41528F1465AAD30F9BFA32B04B7D7751`.

## TaC9 Suite 13.0.31.4

### NVIDIA Profile Inspector update

GPU Studio now uses the updated **617.42.txt** profile for standalone imports, automatic installations, chosen driver versions, and rollbacks.

The Suite updates when you open it. On PCs with NVIDIA graphics, a one-time **NVIDIA 617.42 update** notice on Home guides you through the next step. Save your work and close games first.

- **Already running NVIDIA 617.42?** The notice shows **Driver installed**. Select **Apply profile only** and confirm to import the new settings and keep your installed driver.
- **Need driver 617.42?** Select **Install driver only**. The Suite checks compatibility and selects that exact version for a clean installation. This option runs driver cleanup and leaves the new profile for you to apply separately.

After the driver installation, restart Windows. Open **GPU Studio → Apply NVIDIA Profile Inspector Profile** to import the new settings. The regular full installation workflows in GPU Studio still apply the profile as part of setup.

Your Christmas Round 2 ticket stays available on Home. Each PC keeps its original pick.

### Download integrity

For a fresh install, [download TaC9 Suite 13.0.31.4 for Windows](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.31.4/TaC9-PC-Optimization-Suite-V3.exe). The executable is 677,410,544 bytes. Its SHA-256 is `1FEBF10E62A1138D3CDBA5130E7CBC1B222558481B8A3095119E1F67006751E6`.

## TaC9 Suite 13.0.31.3

### Christmas tickets

Open **Home → View my Christmas ticket** to see your Round 2 prize and its unique code. This update repairs the secure connection that prevented some PCs from retrieving their tickets. If your first request failed, the Suite automatically retries your saved box at startup and opens the ticket on Home once it verifies the prize. If your gift was already recorded, the Suite retrieves that original prize. You can also select **Retry prize check**.

The picker opens your selected present, including when Windows uses the fallback artwork. To redeem, copy the code from your ticket and open a private ticket in the [official TaC9 Discord](https://discord.gg/3nrUffpVzt).

### Personal Settings

Select **View source** in Personal Settings or beside its action in Optimization Suite. You can read or copy the launcher, Apply and Restore logic, Windows and service settings, Recommended Debloat, and Recommended Cleanup. The viewer opens with the complete code and lets you jump to individual sections.

For a fresh install, [download TaC9 Suite 13.0.31.3 for Windows](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.31.3/TaC9-PC-Optimization-Suite-V3.exe). The executable is 677,399,744 bytes. Its SHA-256 is `261A2633647F9C8E05F3E92307BC3FC04FF72C3F98C6B05F3B6ACB6CD4891CE2`.

## TaC9 Suite 13.0.31.2 · Christmas Gift Round 2

**Everyone starts fresh. All Christmas gift results and coupons from the previous round are void, including previous free Level 3 Opti tickets. Only a ticket from Round 2 can be claimed.**

1. Open the updated Suite and choose one of the three presents.
2. Your present reveals either **$50 off a TaC9 OS Level 3 Opti** or **a free TaC9 OS Level 3 Opti**.
3. On Home, select **View my Christmas ticket** to reopen your coupon, copy your unique claim code, and share it in a private support ticket in the [official TaC9 Discord](https://discord.gg/3nrUffpVzt). Free Level 3 Opti tickets have a **WIN** code. Support verifies the prize and checks whether the code has already been redeemed.

### Christmas opening

On your first pick, Santa invites you to choose a present. His voice plays locally with timed captions. Six shapes of ice crystals drift and tumble at different depths as Rudolph leads Santa's 3D sleigh and four pairs of reindeer into Home on first and repeat launches. A rotating Christmas globe appears in the upper-left corner of the Suite. If you close the Suite before choosing a present, the gift picker reopens on your next launch.

### Personal Settings

- Personal Settings now applies the reviewed startup configuration to eligible Windows services, records their previous values for Restore, and leaves their running state alone. Services already configured as requested are skipped.
- Windows Search shows its current service state next to your choice. **On** starts indexing immediately and sets automatic startup, with delayed startup where supported. **Off** stops indexing and disables startup. Restore brings back the original startup mode and running state. If Windows Search is missing or Windows rejects the change, Personal Settings reports the failed choice. These choices work independently of the Xbox and VALORANT options.
- If you use Xbox or Game Pass, choose **Yes** for Xbox in Personal Settings. This keeps Xbox apps, Game Bar, and your existing Xbox sign-in, controller, capture and Store download settings. It also preserves IPv6 and Teredo. During this flow, Recommended Cleanup targets eligible browser caches and Suite setup files and preserves shared caches and the Recycle Bin. You can choose Xbox and VALORANT together.
- Choosing **Yes** for VALORANT checks the Windows virtualization and Memory Integrity prerequisites. On supported PCs it can restore the required settings and return a disabled, verified Riot Vanguard user service to Manual. The Suite reports prerequisites that need attention, including firmware or driver compatibility.

### Desktop icon and update

The Suite refreshes its Christmas desktop icon when the update opens, including existing Suite shortcuts. Installed copies check for updates at startup. All Suite workspaces remain free.

For a fresh install, [download TaC9 Suite 13.0.31.2 for Windows](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.31.2/TaC9-PC-Optimization-Suite-V3.exe). The Windows executable is 668,258,160 bytes. Its SHA-256 is `EF5FAED0D9E52661BBFB42524617760814750583BB67C11D60C105001BB6E8D0`.

## TaC9 Suite 13.0.31.0 · Christmas Edition

**Every Suite workspace is free to use.** Open the Suite and choose a tool. Windows optimization, repair, GPU Studio, Debloat, ISLC, and the other workspaces all work without entering a license key. The TaC9 OS Level 3 Opti is a separate service.

### Your Christmas present

On your first Christmas launch, choose the burgundy, evergreen, or tartan present. Your chosen present reveals either $50 off a TaC9 OS Level 3 Opti or a free Level 3 Opti. Open your gift ticket on Home, copy the claim code shown there, and open a private support ticket in the [official TaC9 Discord](https://discord.gg/3nrUffpVzt).

### Around the Suite

- A Christmas gaming room, animated ornament, and new desktop icon welcome you into the Suite.
- The Christmas colors carry through the workspaces, Socials emblems, menus, and PC Health Center.
- PC Health Center shows progress while Windows collects live information and offers Retry if the read takes longer than expected.

### Get the release

Installed copies check automatically at startup. For a fresh installation, [download TaC9 Suite 13.0.31.0 for Windows](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.31.0/TaC9-PC-Optimization-Suite-V3.exe).

The Windows executable is 627,202,656 bytes. Its SHA-256 is `A92B67C2573B3AF17147B7569FC29B997E6EAFF535B554BD82029493BC1671E6`.

## V3 13.0.30.2 — December 10, 2026

### New startup animation and desktop icon

The startup globe now reads **TaC-_-9 SUITE**. The two lines are centered around a gold divider, with white chrome lettering and animated blue and gold honey. The globe spins slowly while the Suite loads, then accelerates and clears to reveal the workspace. The desktop icon uses the same emblem.

### Personal Settings

Applying **TaC9 Personal Settings** now sets the Windows CPU scheduling value `Win32PrioritySeparation` to `42` (`0x2A`), including when the streaming option is selected. **Restore** brings back the value saved before Apply.

### Get the release

Existing installations check for the update automatically when the Suite opens. For a fresh install, download the Windows executable. [Download TaC9 Suite 13.0.30.2](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.30.2/TaC9-PC-Optimization-Suite-V3.exe)

### Download integrity

The Windows executable is 379,785,808 bytes. Its SHA-256 is `4E4CF1730F5A2F7422E04A94DCE066F16D27BA4C51B7965FA16B565E9E06F964`.

## V3 13.0.30.1 — December 8, 2026

### Desktop icons

In **Windows Settings → Desktop**, choose **Desktop icons → Off** to hide everything on the desktop, or **On** to show it again. The change takes effect in the current Explorer session. You can also change **This PC**, **Recycle Bin**, **User folder**, **Network**, and **Control Panel** individually. Turning all desktop icons back on respects those individual choices.

If Explorer still shows an icon that the Suite previously saved as **Off**, the row now shows both states. Select **Off** again to apply it. Choose **Restore original** to bring back the saved preference when available.

We verified the master switch, all five individual icons and Undo on a Windows 11 desktop. We also checked the Windows default choices for Recycle Bin and User folder.

### Other Windows Settings changes

- Windows Settings accepts inventory results that arrive after the first wait. Opening it during the Suite’s startup update check also gives that check time to finish.
- **Notification banners** now changes the Windows notifications switch and verifies the active permission. Windows Settings may open briefly. If an earlier choice differs from Windows, selecting it again applies it. **Restore original** brings back the previous permission and registry values.
- File Explorer controls for file extensions, hidden files, item checkboxes and the status bar now read Explorer’s active preference. You can reapply a saved choice if Explorer still has a different value.
- The Widgets control explains when the Windows Web Experience Pack is unavailable or a Windows policy has turned Widgets off.
- The Suite distinguishes settings it verified in Windows from settings it saved. We also checked Explorer’s start folder, compact row spacing, title-bar paths and visible taskbar clock seconds in a Windows 11 session.

### Get the update

Open the Suite. It checks for the update automatically and reopens after installation. The version shown in the Suite should be **13.0.30.1**. For a fresh install, download **TaC9-PC-Optimization-Suite-V3.exe** from this release.

The Windows preference source and the operations shown by **View source** are available in the versioned repository. [Windows Settings source](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/blob/v13.0.30.1/source/src/PremiumWindowsPreferences.ps1) · [Explorer refresh code](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/blob/v13.0.30.1/source/src/PremiumPreferenceShellRefresh.ps1)

### Download integrity

- **Download** [TaC9 for Windows](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.30.1/TaC9-PC-Optimization-Suite-V3.exe)
- **Size** 275,742,672 bytes
- **SHA-256** `8C54CB4FB6611F13A26EBCDED6DE71D9BF1CFF588ABCE87D650AB95CEC60D2FB`

## V3 13.0.30.0 - December 8, 2026

### Windows settings and optimization source

- **Windows Settings** offers 47 controls. TaC9 marks its recommended choice for 46 of them. Supported desktop, taskbar, Explorer, pointer and clipboard changes take effect in the current Windows session. The Suite refreshes its displayed values when you return from Windows Settings.
- **Individual tweaks** covers 33 changes with a choice menu. Choose **View source** for the apply or reset command and expand **Registry values** for the affected paths and values. Undo is available when a saved original exists.
- **View source** opens the selected operation on all 34 optimization cards. For example, open **Windows Repair → DISM + SFC Full Repair → View source** to see DISM ScanHealth, DISM RestoreHealth, and SFC Scannow in order. Opening the preview is read-only. Services show their profile targets. Some tools, including the VALORANT checker, have a shared preview.
- **Home** displays Windows, CPU, graphics, memory, motherboard, security, power and storage information on its own page. **Optimization Suite → Startup Manager** lets you review startup apps and scheduled tasks and change the selected entry.

### Cleanup, debloat and network tools

- **Cleanup** offers a recommended selection after a scan. Review the file and folder counts before cleaning. The temporary-file pass can remove eligible folders as well as files, and reports items retained in use or protected by Windows.
- **Debloat Tool** expands the recommended apps and includes a separate **Disable Windows AI features** choice for supported systems. Review the selections and the AI setting before confirming removal.
- **MW4 Network Test** adds a dedicated sidebar workspace. Review the detected adapter, run a connection test, and compare measurements from live matches before and after a change. The available driver settings depend on the adapter. For game-reported results, turn on Server Latency and Packet Loss in MW4 and use a live match.

### Get the update

Open the Suite and choose **Check for Updates**, or [download the Windows executable from this release](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.30.0/TaC9-PC-Optimization-Suite-V3.exe). After updating, open **Windows Settings**, choose the setting you want, and select the new value. The row will tell you when a game, Explorer or Windows itself needs a restart.

### Download Integrity

- Filename `TaC9-PC-Optimization-Suite-V3.exe`
- Size 275,709,616 bytes
- SHA-256 `CD7A108C85B9AA4766F316933965BA8614E55976240A4CBD41D3BA061CC2F325`

## V3 13.0.29.2 - November 17, 2026

### What changed

- Added **App Updater**, a separate workspace for scanning supported installed apps, selecting available updates, reviewing the exact apps and versions, and running their installers through WinGet.
- Scan results hide current apps and entries without an available update. **Search available updates** filters the scanned list by app name or package ID. Saved exclusions and package pins are respected.
- Active App Updater installer windows and new dialogs are brought forward when Windows allows it, including restoring minimized installer windows.
- Update results verify the installed version afterward and show the before, target, and detected versions. An unchanged or unverified version is reported as **Update not confirmed**; installer failures and required restarts remain visible.
- Replaced the bundled NVIDIA Profile Inspector settings with the supplied **621.24.txt** throughout GPU Studio's profile-application paths, including standalone profile application and the driver-install workflows that apply the bundled profile.
- **Create Request** now includes the saved license key in the license-support request file, rather than only saying a key is present. Share that request file privately in a support ticket.

### How to use

**App updates:** Open **App Updater → Scan Apps**, search if needed, select the desired updates, then choose **Review selected updates**. Save your work and close the selected apps yourself before confirming **Install selected updates**. Scanning and searching do not install apps. If WinGet setup is needed, the Suite offers it as a separate reviewed action.

**NVIDIA profile:** Open **GPU Studio → Apply NVIDIA Profile Inspector Profile** to apply the new **621.24** settings. This standalone action requires no license key and applies only the Inspector profile. Existing driver-install flows use the same new bundled profile when their profile step runs. Updating the Suite alone does not apply GPU settings or reinstall a driver.

**Get this version:** Use **Check for Updates** in the Suite or download the full EXE from this release. The app version and signed update manifest both identify **13.0.29.2**.

### Download Integrity

- File: `TaC9-PC-Optimization-Suite-V3.exe`
- Size: **274902032 bytes**
- SHA-256: `5D16C7F13C09DFF84E876413CEBD9E139C4E1BFF6BB5CDBEA8125A4D474DBAC5`

[Download V3 13.0.29.2](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.29.2/TaC9-PC-Optimization-Suite-V3.exe) | [Release page](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/tag/v13.0.29.2)

## V3 13.0.28.0 - November 15, 2026

- **Readable license details:** The License window shows your saved customer/Discord name, saved key with Show/Copy controls, last saved date on this PC, and last successful online verification. You can save or change the display name without replacing your key. Issued and expiry dates appear only when provided by the license service; otherwise they show **Not provided**.
- **Readable license file:** Adds **License Details.txt** beside the protected `license.tac9` in your Desktop **TaC-_-9s Opti Folder → License** folder. The text file includes the full saved key and recorded details. The encrypted file continues to handle activation.
- **NVIDIA Control Panel startup fix:** GPU Studio now follows a verified Control Panel replacement process during first-launch setup and allows one limited initialization retry if its process exits. It still checks that Control Panel is responsive and ready before continuing. Failure logs now include process-exit and retry details.

**View your license:** Update to **13.0.28.0**, open **License**, enter your customer/Discord name if needed, and choose **Save name**. Use **Open details file** for the readable copy. Choose **Check access** to check your saved access. Verification details update after a successful online check; cached access checks do not change that date. Keep the details file private because it contains your key.

The Control Panel fix is used by GPU Studio's driver setup flows. Updating the Suite does not reinstall a driver or reapply settings.

App, file, runtime, GitHub release, and signed update-feed version: **13.0.28.0**.

### Download Integrity

- File: `TaC9-PC-Optimization-Suite-V3.exe`
- Size: **263460560 bytes**
- SHA-256: `5F14FBD9DCD17413279462240DE191554F2774456F85F0C3AF700D015C681837`

[Download V3 13.0.28.0](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.28.0/TaC9-PC-Optimization-Suite-V3.exe) | [Release page](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/tag/v13.0.28.0)


## V3 13.0.27.0 - November 12, 2026

- **Apply NVIDIA Profile Inspector Profile now requires no license key.** Use the standalone Apply action in GPU Studio without activating a paid Suite license.
- **Standalone Apply imports and saves only the bundled NVIDIA profile.** It uses the existing approved **621.14.txt** preset directly. Settings contained in that profile still apply; the action no longer performs extra Control Panel installation or initialization, advanced 3D selection, forced refresh-rate/OpenGL choices, or a separate ReBAR refresh.

**How to apply:** Update the Suite to **13.0.27.0**, close games, then open **GPU Studio → Apply NVIDIA Profile Inspector Profile → Confirm**. If the License dialog appears at startup, close it to use this key-free action. A driver reinstall is not required. Updating the Suite alone does not apply the profile.

Automatic driver installation, rollback, and other protected tools retain their existing setup steps and license requirements.

App, file, runtime, GitHub release, and signed update-feed version: **13.0.27.0**.

### Download Integrity

- File: `TaC9-PC-Optimization-Suite-V3.exe`
- Size: **263878544 bytes**
- SHA-256: `40A2D83C513AAF365226F083B6FE8F2AAD8588F8E51F40DE09E3E9CAF1ACF239`

[Download V3 13.0.27.0](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.27.0/TaC9-PC-Optimization-Suite-V3.exe) | [Release page](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/tag/v13.0.27.0)

## V3 13.0.26.1 - November 8, 2026

- **Corrected MW4 config for Steam, Battle.net, and Xbox:** uses the newly supplied `s.1.0.cod26.txt` with the custom FPS limiter **disabled**. This corrects the enabled limiter in 13.0.26.0. The stored gameplay, menu, and background limit values remain 300, but the custom limiter is off. The DLSS model is **Transformer**. Stored multi-frame preferences are Fixed with a 300 target; frame generation itself remains off.
- **NVIDIA Profile Inspector preset `621.14.txt` throughout GPU Studio:** included in Automatic GPU Debloat, Choose Driver, Roll Back Driver, and Apply NVIDIA Profile Inspector Profile.
- **Intel P-core worker selection for MW4 and BO7:** detected P-cores with active Hyper-Threading use P-core count minus one; detected P-cores without active Hyper-Threading use half the P-core count. **8 P-cores with HT = 7 workers; 8 P-cores without HT = 4 workers.**

**Apply the MW4 config:** Update the Suite, close the game, open **COD Config Installer → MW4**, select your launcher, then click **Install configuration**. This also selects the CPU worker count. If you installed the MW4 config from **13.0.26.0**, install it again from **13.0.26.1** to apply the corrected FPS-limiter setting.

**Apply the NVIDIA preset to your current driver:** Close games, then open **GPU Studio → Apply NVIDIA Profile Inspector Profile**. A driver reinstall is not required.

Updating the Suite alone does not apply either preset. Use **Check for Updates** or download the complete Suite below. Version **13.0.26.1** is newer than 13.0.26.0 so existing installations can receive the correction.

App, file, runtime, GitHub release, and signed update-feed version: **13.0.26.1**.

### Download Integrity

- File: `TaC9-PC-Optimization-Suite-V3.exe`
- Size: **263875200 bytes**
- SHA-256: `5C12E69AFFB0F5A361870C5110CE3D997F09AFD2F7EAA872009C8846665E63FD`

[Download V3 13.0.26.1](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.26.1/TaC9-PC-Optimization-Suite-V3.exe) | [Release page](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/tag/v13.0.26.1)

## V3 13.0.26.0 - November 8, 2026

- **MW4 config updated for Steam, Battle.net, and Xbox:** includes the new supplied `s.1.0.cod26.txt`, enables custom FPS limits with gameplay, menu, and background limits at **300 FPS**, and changes the DLSS model to **Transformer**. Stored multi-frame preferences change to Fixed with a 300 target; frame generation itself remains off.
- **NVIDIA Profile Inspector preset updated to `621.14.txt` throughout GPU Studio:** Automatic GPU Debloat, Choose Driver, Roll Back Driver, and Apply NVIDIA Profile Inspector Profile all use the new preset.
- **Intel P-core worker selection updated for MW4 and BO7:** detected P-cores with active Hyper-Threading use P-core count minus one; detected P-cores without active Hyper-Threading use half the P-core count. **8 P-cores with HT = 7 workers; 8 P-cores without HT = 4 workers.**

**Apply the MW4 config:** Close the game, open **COD Config Installer**, select **MW4** and your launcher, then install the config.

**Apply the NVIDIA preset to your current driver:** Close games, open **GPU Studio → Apply NVIDIA Profile Inspector Profile**. A driver reinstall is not required.

Updating the Suite alone does not apply either preset. Use **Check for Updates** or download the complete Suite below.

App, file, runtime, GitHub release, and signed update-feed version: **13.0.26.0**.

### Download Integrity

- File: `TaC9-PC-Optimization-Suite-V3.exe`
- Size: **263875232 bytes**
- SHA-256: `0398B24C9C430F87E3ECB4D4C43344859A02DA24D1316137800C4477E909E53F`

[Download V3 13.0.26.0](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.26.0/TaC9-PC-Optimization-Suite-V3.exe) | [Release page](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/tag/v13.0.26.0)

## V3 13.0.25.0 - November 3, 2026

Adds **Cleanup** as its own workspace in the complete Suite, with a scan, category selection, estimated sizes, and results showing what was removed or retained.

- **Recommended cleanup:** user and Windows temporary files and empty folders; Brave, Chrome, Edge, and Firefox caches; Delivery Optimization; thumbnails; crash dumps; verified leftovers from completed Suite updates; and Recycle Bin.
- **Separate manual selections:** NVIDIA, AMD, and DirectX shader caches; Black Ops 7 and MW4 shader caches for detected Battle.net, Steam, and Xbox installations; archived Windows error reports; and Windows component cleanup.
- **No age cutoff** for temporary files, browser caches, crash dumps, or archived error reports. File cleanup skips items that are in use, protected, or changed after scanning, and reports retained items. Large scans show when only a partial batch was captured.
- **Recycle Bin runs last.** After confirmation, Windows permanently empties your Windows account's entire Recycle Bin across all drives, **including items added since scanning**. The result checks whether Windows reports the bin empty.
- **Windows component cleanup uses DISM StartComponentCleanup**, with no ResetBase. It removes superseded components; it is separate from RestoreHealth repair. Delivery Optimization uses the supported Windows cache command and preserves pinned content.

**Use it:** Update the Suite, open **Cleanup → Scan**, review the selections, then choose **Clean Selected**. Updating alone does not delete files.

File cleanup preserves browser passwords, cookies, history, downloads, game configs, saves, and required Suite recovery files. **Those protections do not apply to items already in the Recycle Bin when you choose to empty it.** Keep crash dumps unchecked if they are needed for an unresolved support case. Shader caches rebuild after removal and may temporarily increase loading time or stutter.

### Download Integrity

- App/runtime/file/signed update feed: **13.0.25.0**
- GitHub release tag: **v13.0.25.0**
- File: `TaC9-PC-Optimization-Suite-V3.exe`
- Size: **263873920 bytes**
- SHA-256: `AF027074F3D75ED3BCCEC6336F0DB4F241C9E7D6BBA92EEABC779A4C16B6B300`

[Download V3 13.0.25.0](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.25.0/TaC9-PC-Optimization-Suite-V3.exe?tac9_build=13.0.25.0) | [Release page](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/tag/v13.0.25.0)

## V3 13.0.24.10 - October 27, 2026

Updates the default **NVIDIA Profile Inspector preset to 620.21.txt** throughout GPU Studio under the same **13.0.24 release**.

- Uses the new preset for **Automatic GPU Debloat**, **Choose Driver**, **Roll Back Driver**, and **Apply NVIDIA Profile Inspector Profile**.
- Refreshes the portable/Desktop Inspector package and cached Suite preset. Retires unchanged older Suite exports while preserving exports you have edited.

**Apply it to your current driver:** Update the Suite, close games, then run **GPU Studio → Apply NVIDIA Profile Inspector Profile**. **You do not need to reinstall your driver.** Updating the Suite alone does not apply the GPU settings.

Use **Check for Updates** or the download below.

### Download Integrity

- App/runtime/file/signed update feed: **13.0.24.10**
- Existing GitHub release tag: **v13.0.24**
- File: `TaC9-PC-Optimization-Suite-V3.exe`
- Size: **263641648 bytes**
- SHA-256: `9A986D5041D53963765F44A1582F3CAE40DFA2D53B9E6F7AF3245BB7A91E9F8A`

[Download V3 13.0.24.10](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.24/TaC9-PC-Optimization-Suite-V3.exe?tac9_build=13.0.24.10).

## V3 13.0.24.9 - October 22, 2026

Updates the shared **MW4 config for Steam, Battle.net, and Xbox App** under the same **13.0.24 release**.

- Sets both display-mode preferences to **Fullscreen borderless window**.
- Selects **CNN** for the DLSS model.

**Test Fullscreen Exclusive and Borderless, then use whichever feels better on your system.**

**Apply the config:** Update the Suite, close MW4, then open **COD Config Installer**, choose **MW4** and your launcher, and install the configuration. Updating the Suite alone does not replace your game config.

Use **Check for Updates** or the download below.

### Download Integrity

- App/runtime/file/signed update feed: **13.0.24.9**
- Existing GitHub release tag: **v13.0.24**
- File: `TaC9-PC-Optimization-Suite-V3.exe`
- Size: **263195808 bytes**
- SHA-256: `75A5DA11347ACE930CC6C51CA748CF60EB5098671BF72DAEBFF64BD0AB2239D3`

The 13.0.24.9 executable has been superseded within the same release by **13.0.24.10**. Its size and checksum above are historical. Use the current download at the top of this page.

## V3 13.0.24.8 - October 21, 2026

Updates the default **NVIDIA Profile Inspector profile** under the same **13.0.24 release**.

- Uses the supplied **617.21.txt** profile for automatic NVIDIA driver setup, GPU Studio profile apply, the Desktop Inspector package, and cached Suite defaults.
- Prevents the exporting PC's OpenGL GPU selection from carrying over to a different PC. The existing detected-GPU/default handling remains in place.
- Refreshes old cached profiles and retires the unchanged old Suite export, while preserving customer-modified exports.

To apply the new profile to your existing driver, update the Suite and run **GPU Studio → Apply NVIDIA Profile Inspector Profile**. Updating alone does not apply GPU settings. Preferred refresh rate remains **Application-controlled**. The rollback fixes below are included.

### Download Integrity

- App/runtime/file/signed update feed: **13.0.24.8**
- Existing GitHub release tag: **v13.0.24**
- File: `TaC9-PC-Optimization-Suite-V3.exe`
- Size: **263195824 bytes**
- SHA-256: `1BD56D7CE27D2DA347EF7D0F786B0AC6E72E56DDBA2FCB00AEA3CC92807E31FE`

The 13.0.24.8 executable has been superseded within the same release by **13.0.24.9**. Its size and checksum above are historical. Use the current download at the top of this page.


## V3 13.0.24.7 - October 21, 2026

Fixes **GPU Studio's Roll Back Driver** under the existing **13.0.24 release**.

- Reinstalling the same NVIDIA driver keeps the earlier verified driver record instead of replacing it with the version already installed.
- Waits until the selected driver package is verified before saving a replacement record. Canceling or failing during package preparation leaves the earlier record unchanged.
- Shows **Already installed** and disables rollback when the saved driver matches the current driver, instead of presenting it as a different previous version.
- Checks the saved record's integrity, PC ownership, and GPU identity before offering rollback.

Open the Suite to check for the update automatically, or select **Check for Updates**. Updating alone does not reinstall a driver. If the only saved driver is already installed, this update cannot recreate an earlier version that was not retained.

### Download Integrity

- App/runtime/file/signed update feed: **13.0.24.7**
- Existing GitHub release tag: **v13.0.24**
- File: `TaC9-PC-Optimization-Suite-V3.exe`
- Size: **263191184 bytes**
- SHA-256: `696E2BC4D682BC8C90188AB56782A08CD8583A027D60179CE56C657132AF38B4`

The 13.0.24.7 executable has been superseded within the same release by **13.0.24.8**. Its size and checksum above are historical. Use the current download at the top of this page.

## V3 13.0.24.6 - October 21, 2026

Fixes the Suite's **DISM and SFC repair flow** under the existing **13.0.24 release**.

- Updates the bundled repair scripts and verifies cached repair files so older or damaged copies are refreshed.
- Keeps the Windows error code visible in the final result, with guidance when Windows cannot find its repair files.
- Corrects repair status reporting: failed or incomplete repairs show an error or warning, and reaching 100% does not by itself count as a successful repair.
- Preserves restart requirements after a successful repair.

Open the Suite to check for the update automatically, or select **Check for Updates**. Updating the Suite does not run Windows repairs. If Windows reports missing repair content, Windows Update access or a matching Windows repair source may still be needed.

### Download Integrity

- App/runtime/file/signed update feed: **13.0.24.6**
- Existing GitHub release tag: **v13.0.24**
- File: `TaC9-PC-Optimization-Suite-V3.exe`
- Size: **263628864 bytes**
- SHA-256: `6AE71392F998077001A30E71C6732EDCA2AE9486A469C1EDBDC49DD8A9E18C9D`

The 13.0.24.6 executable has been superseded within the same release by **13.0.24.7**. Its size and checksum above are historical. Use the current download at the top of this page.

## V3 13.0.24.5 - October 21, 2026

Fixes the NVIDIA Control Panel preview-mode setting under the existing **13.0.24 release**.

- Automatic NVIDIA driver setup and GPU Studio's **Apply NVIDIA Profile Inspector Profile** now select **Use the advanced 3D image settings** and apply the change.
- Reopens NVIDIA Control Panel in a separate session to verify the selection was saved. If it cannot confirm the setting, the Suite shows a completion note with the manual steps and continues the remaining profile settings.

**If you updated before this fix:** Open **NVIDIA Control Panel → Adjust image settings with preview → Use the advanced 3D image settings**, then click **Apply**. **No NVIDIA driver reinstall is needed.** Updating the Suite alone does not change this setting.

### Download Integrity

- App/runtime/file/signed update feed: **13.0.24.5**
- Existing GitHub release tag: **v13.0.24**
- File: `TaC9-PC-Optimization-Suite-V3.exe`
- Size: **263617648 bytes**
- SHA-256: `99BB9E67C483FCFB451E44A0AB2F5880B18305EE660D3B10E6033AF0DF568DD8`

The 13.0.24.5 executable has been superseded within the same release by **13.0.24.6**. Its size and checksum above are historical. Use the current download at the top of this page.

## V3 13.0.24.3 - October 18, 2026

Updates the shared **MW4 config for Xbox, Battle.net, and Steam** under the existing **13.0.24 release**.

- Disables depth of field (`DofEnable = Off`).
- Disables world depth of field (`DofWorldDisable = true`).

Existing per-PC hardware and window settings are preserved during installation.

Update the Suite, close MW4, then open **COD Config Installer → MW4 → your launcher → Install Configuration** to apply the new preset. Updating the Suite alone does not change the installed game config.

### Download Integrity

- App/runtime/file/signed update feed: **13.0.24.3**
- Existing GitHub release tag: **v13.0.24**
- File: `TaC9-PC-Optimization-Suite-V3.exe`
- Size: **263594800 bytes**
- SHA-256: `79E3CDE4CD6E95FF2F01F071A0AB47F2B76957A10043C6FC95A4FB1413297B85`

The 13.0.24.3 executable has been superseded within the same release by **13.0.24.5**. Its size and checksum above are historical. Use the current download at the top of this page.

## V3 13.0.24.2 - October 17, 2026

Improves automatic updates under the existing **13.0.24 release**.

- Retries interrupted update downloads up to three times within a shared 15-minute limit; partial downloads cannot be installed.
- Retries temporary startup failures after the workspace opens, with two deferred attempts that wait for active maintenance to finish.
- Keeps an incomplete update check visible, with **Check for updates** and **Download latest** buttons.
- Records verified installation and restart outcomes separately from the update check; a failed replacement restores the previous app when possible.

All download signature, checksum, and package-authentication checks remain required. The complete Suite includes the revised MW4 preset from 13.0.24.1. Updating the Suite alone does not apply game configs or Windows settings.

Open the Suite to check automatically, or use **Check for Updates**. A much older copy with a broken embedded updater needs the current EXE opened once; no PowerShell commands or diagnostic log collection are required to install this version. Saved license and settings are retained.

### Download Integrity

- App/runtime/file/signed update feed: **13.0.24.2**
- Existing GitHub release tag: **v13.0.24**
- File: `TaC9-PC-Optimization-Suite-V3.exe`
- Size: **263595472 bytes**
- SHA-256: `CB9833325F272B179D9A8BA25BF484EA5996A42B36225A27244677E1ACB8B71A`

The 13.0.24.2 executable has been superseded within the same release by **13.0.24.3**. Its size and checksum above are historical. Use the current download at the top of this page.

## V3 13.0.24.1 - October 16, 2026

Revises the supplied **MW4 config** under the existing **13.0.24 release**, for Battle.net, Steam, and Xbox App.

- Sets `DisplayMode` and `PreferredDisplayMode` to **Fullscreen**, replacing Fullscreen borderless window.
- Sets `DLSSPerfModeMP` to **Maximum Performance**, replacing Ultra Performance.

Update the Suite, close MW4, then use **COD Config Installer → MW4 → your launcher → Install Configuration** to apply the revised preset. Updating the Suite alone does not change the installed game config.

### Download Integrity

- App/runtime/file/signed update feed: **13.0.24.1**
- Existing GitHub release tag: **v13.0.24**
- File: `TaC9-PC-Optimization-Suite-V3.exe`
- Size: **263578224 bytes**
- SHA-256: `988F62780EC6E95415BD7C94F275D0F4414A2EA3682EB6F650A11E378E74BE0F`

The 13.0.24.1 executable has been superseded within the same release by **13.0.24.2**. Its size and checksum above are historical. Use the current download at the top of this page.

## V3 13.0.24 - October 16, 2026

Adds the current **MW4 config** to COD Config Installer for **Battle.net, Steam, and Xbox App**.

- Applies the supplied `s.1.0.cod26.txt` preset while preserving each PC's existing display, GPU, and audio-device details. The existing automatic CPU worker selection also applies to MW4.
- Saves the original MW4 config in a separate backup and supports **Restore Original**.
- Validates the selected launcher's `cod26\shadercache` before cleanup. If the cache is missing or cannot be detected, config installation continues and reports cleanup as skipped.
- Removes the **MW4 Beta** button. The game selector now shows **BOPS7** and **MW4**.

Launch MW4 once and close it, then open **COD Config Installer → MW4 → your launcher** to apply the config. Updating the Suite alone does not apply it.

### Download Integrity

- App/release: **13.0.24**
- Runtime/file/signed update feed: **13.0.24.0**
- GitHub release tag: **v13.0.24**
- File: `TaC9-PC-Optimization-Suite-V3.exe`
- Size: **263578208 bytes**
- SHA-256: `B7E3ADC0B6E84B137D69CAA663AC21857D992F816C5CF39ECCAFF76DA09BB32D`

The original 13.0.24 executable above has been superseded within the same GitHub release by build **13.0.24.1**. Its original size and checksum are retained here as historical information. Use the current download at the top of this page.

## V3 13.0.23 - October 15, 2026

Startup compatibility maintenance update, published under the existing **13.0.20 release page**. The app/runtime/file/signed-feed version is **13.0.23.0** so supported existing online installations detect a newer build during startup.

- Retains the approved blue/gold honey globe, animated lettering, matching emblem, and prepared-workspace fade.
- Plays the opening as a **1080p, 60-fps animation**, avoiding the full live 3D scene during startup.
- Keeps the globe rotating slowly with moving honey while native startup checks finish. Readiness triggers acceleration and the original honey pull-in, burst, and ending. The full opening does not replay while waiting.
- Switches to the still emblem if playback is missing or stops advancing. Fallback still waits for normal preparation; it does not bypass licensing or action permissions.
- Defers workspace 3D icons until startup finishes and retains still artwork in fallback mode.
- Preserves all eight workspaces, six interface languages, saved settings, and existing maintenance workflows.

Verified normal playback, deliberately delayed native preparation with continued globe motion, missing/stalled main and waiting media, simple-splash mode, all eight native workspaces, protected-package integrity/extraction, and 18,111 language checks locally. Results are not a guarantee for every PC or graphics-driver combination. Updating the application does not apply Personal Settings, change Windows settings, or update an ISO.

### Download Integrity

- Current app build: **13.0.23**
- Runtime/file/signed update feed: **13.0.23.0**
- Existing GitHub release tag: **v13.0.20**
- File: `TaC9-PC-Optimization-Suite-V3.exe`
- Size: **214481776 bytes**
- SHA-256: `8F37E082473FDF0F3DA1CAFE08583E31667F8F228F539294F9F4AB532A23F92C`

[Download the current V3 executable](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.20/TaC9-PC-Optimization-Suite-V3.exe?tac9_build=13.0.23.0). Online copies check the signed feed when opened; Windows may request administrator approval for replacement. If an older copy cannot finish its updater, use this download once. The executable is not Windows Authenticode-signed.

## V3 13.0.22 - October 15, 2026

Added a moving wait segment. Superseded by 13.0.23.0 in the same release to keep the wait slow and start the fast sequence only after native readiness.

## V3 13.0.21 - October 15, 2026

Introduced compatible video startup and bounded playback recovery. Superseded by 13.0.23.0 in the same release to remove the frozen wait frame while startup checks finish.

## V3 13.0.20 - October 15, 2026

New blue/gold honey startup branding for the complete eight-workspace Suite. Release version **13.0.20** uses runtime/file/signed update-feed version **13.0.20.0**.

### Startup and Branding

- Replaces the chamber/lightning splash with the animated honey/globe sequence, including flowing honey, the connected pull-in, and the outward burst.
- Adds honey-coated **TAC9 SYSTEM PREPARATION** lettering, the matching Suite emblem, and a new launcher icon.
- Paints the prepared workspace beneath the splash before a short **0.85-second crossfade**. The ending no longer pushes the camera through the emblem's metallic face.
- Plays once, waits for startup preparation, and releases the renderer after handoff. A still-emblem fallback allows startup to continue when a required visual asset or graphics renderer is unavailable.
- Removes obsolete splash files and redundant embedded artwork copies. The executable is **190526176 bytes**, down from **202127728 bytes** in 13.0.19.1.

![TaC9 honey splash and preparation lettering](screenshots/honey-splash.png)

### Existing Tools and Settings

All eight workspaces and six saved interface languages remain included, along with the current Personal Settings profile, VALORANT Checker & Repair, GPU workflows, game-configuration tools, PC Health Center, license checks, and signed updater.

**Updating or opening the Suite does not apply Personal Settings or change the selected Windows profile.** Existing settings are not automatically reversed. This is an application update, not an update to Windows or an ISO.

Use **Check for Updates**, reopen the Suite for its startup check, or use the complete executable below. Older copies affected by the previous update-installation bug may require one manual download of the current executable.

### Validation

Verified protected-package integrity and extraction, the native Windows startup/fade and all eight sections, desktop/compact/portrait rendering, delayed-startup handoff, visual-asset fallback, and existing interface-language checks. No optimization, driver cleanup, repair, or app-removal actions were executed by the UI verification. Loading time, smoothness, and available graphics support depend on the PC; this is not a universal hardware-compatibility guarantee.

### Download Integrity

- Release: **13.0.20**
- Runtime/file/signed update feed: **13.0.20.0**
- File: `TaC9-PC-Optimization-Suite-V3.exe`
- Size: **190526176 bytes**
- SHA-256: `D0454DF0B6C1C87DA604B89468C4DAFC9E93D45FEE8EB8ED32A47A16B3C7BF95`

The original 13.0.20 executable above has been superseded within the same GitHub release by build 13.0.23.0. Its original size and checksum are retained here as historical information, not as the checksum for the current download. `manifest-v2.json` is signed metadata used by the app updater, not a second app.

## V3 13.0.19.1 - October 11, 2026

This release brings the newer TaC9 Personal Settings profile together with the full build number in the header, the repaired startup updater, DDU configuration repair, and cleanup of resolved GPU logs. The complete eight-workspace Suite is included. The app, file, runtime, signed update feed, and release all use **13.0.19.1**.

### Personal Settings changes

The newer Personal Settings flow now applies these additional registry targets in both the normal and VALORANT profiles, with backup and verification:

| Setting | Applied value |
| --- | --- |
| System Responsiveness | `SystemResponsiveness = 10` |
| Queued Present Limit | `QueuedPresentLimit = 1` |
| I/O Latency Cap | `IoLatencyCap = 0` |
| TCP small-packet buffering | `TcpAckFrequency = 1` and `TCPNoDelay = 1` for detected physical network adapters |

The TCP changes target only confirmed physical, non-virtual adapters. The Suite rechecks each adapter's identity before changing its interface settings, saves the previous values and registry types, and reports a skipped item when no eligible adapter is found. Restart Windows when requested. These settings do not guarantee an FPS increase or lower latency on every PC.

**The normal profile now also turns off Windows Hypervisor launch, Virtual Secure Mode, virtualization-based security (VBS), and Memory Integrity (HVCI) on eligible systems.** These are Windows security and virtualization settings, so this profile changes the protection state and can affect features that depend on the Windows hypervisor. It records the existing state before writing, requires a restart, and skips the virtualization and related Hyper-V service changes when security state is managed, locked, encrypted, or cannot be established safely.

**The VALORANT profile skips that virtualization-disable operation.** Listed Hyper-V services that are disabled are returned to Manual; existing non-disabled startup modes are preserved. Selecting VALORANT does not automatically undo VBS/HVCI or boot settings previously disabled by the normal profile. Use the saved **Restore** or the explicit enable/repair controls, then restart and use **VALORANT Checker & Repair** to recheck the actual running state. The checker still reports any firmware, TPM, Secure Boot, restart, or installation steps separately; selecting a profile does not prove that the game will launch.

The newer **TaC9 Personal Settings** is now the sole active Personal Settings entry. **Old TaC Settings** has been removed from the active interface and action routes; its original implementation is retained in the development archive. The separate Windows optimization cards, Services Profile, Advanced Registry, repair tools, and other workspaces remain available.

Power Plan V2, the Windows Search choice, supported device checks, and the reviewed privacy, input, and service settings remain included. Every Apply still removes the older MPO and fullscreen-disable overrides, with backup and verification.

### App version and automatic updates

- **Full running build in the header:** the top-left label shows **13.0.19.1** beside **PC OPTIMIZATIONS | V3**, including the final build digit.
- **Fixed update installation:** the updater and file-replacement helper calculate SHA-256 directly, fixing the failure where an update downloaded but `Get-FileHash` was unavailable inside the app. Supported tool-update hash checks use the same approach.
- **Fresh release checks:** startup and manual checks preserve fresh metadata requests through GitHub release redirects, retry one temporary fetch failure, and use a version-specific installer link.
- **Clear version results:** a copy newer than the published build now shows both version numbers instead of claiming it is the current public build. Equal versions stay installed, and older versions are eligible for the newer signed release.
- **One small support record:** each check replaces `LastUpdateCheck.json` with its latest result. It does not accumulate a separate file for every check.
- **Verification remains required:** signed release metadata, file checksums, protected-package verification, and replacement safeguards remain in place.

**13.0.19.1 is newer than both the previous public 13.0.16.4 build and the earlier local 13.0.19.0 build.** Use **Check for Updates**, reopen the Suite for its startup check, or download the current V3 executable.

**Some older copies with the file-checking bug may find or download the update without installing it.** Close that copy and download the current V3 executable once. After the fixed copy is installed, future launches use the repaired startup updater.

### GPU setup and diagnostic cleanup

- Repairs missing or stale required DDU options, including `PreventWinUpdate`, and verifies the settings file DDU actually loads before cleanup starts.
- Removes resolved `install.log`, `GPU Activity.log`, and `GPU Last Error.json` after a verified driver installation finishes without warnings and its temporary Windows Update state is restored.
- Preserves warnings, unresolved failures, rollback records, pending recovery evidence, and files that cannot be safely inspected. Standalone profile Apply preserves the shared installation log.
- Keeps the supplied **617.42 NVIDIA Profile Inspector profile** across driver setup and GPU Studio, **Application-controlled** Preferred refresh rate, and **Disable MPO** unchecked in newly prepared NVCleanstall packages.
- Keeps GPU hardware and package compatibility checks, the previous-driver record, supported monitor setup, and existing OpenGL GPU fallback behavior.

The DDU repair does not permanently disable Windows Update. Updating the Suite does not reinstall a GPU driver.

### Complete Suite retained

All eight workspaces remain included: Optimization Suite, Windows Repair, GPU Studio, COD Config Installer, Debloat Tool, ISLC Setup, PC Health Center, and Socials. This release retains the six saved interface languages, the original navigation layout, VALORANT Checker & Repair, Power Plan V2, standalone Full System Cleanup, game-configuration fixes, and supported PC Health sensors.

**Installing or opening this update does not apply Personal Settings.** There is no need to rerun that profile merely to update the app. Apply it only when you want the selected profile's settings, including the changes described above, and restart when requested. Existing settings are not automatically reversed by updating.

### Validation

- Verified the complete protected executable and all eight native screens without applying maintenance actions.
- Confirmed that the newer 13.0.19 Windows settings source is preserved exactly and the earlier public GPU fixes are included.
- Passed 2,994 updater assertions across 122 cases, including startup and manual update eligibility for 45 older customer versions, exact-version behavior, signature checks, and blocking unintended downgrades.
- Passed the packaged language and Personal Settings regression checks, including both normal and VALORANT paths using isolated fixtures.
- Checked the standalone downloader against malformed/tampered release information and a real signed download; it retains verification while accepting the approved version-specific download link.

### Download integrity

- App/release/file/runtime/updater: **13.0.19.1**
- File: `TaC9-PC-Optimization-Suite-V3.exe`
- Size: **202127728 bytes**
- SHA-256: `B1AF836A3C4DE829207A25F954A7507C429E577B68E978C25E45D8E748C64662`

[Download the complete V3 executable](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.19.1/TaC9-PC-Optimization-Suite-V3.exe?tac9_build=13.0.19.1). `manifest-v2.json` is the signed metadata used by the app updater.

## V3 13.0.16 - October 9, 2026; updated October 11, 2026

This release adds a saved language selector to the complete TaC9 Suite while preserving the original navigation and card layout.

### October 11 startup updater fix - file 13.0.16.4

Fixes a confirmed failure where the Suite found and downloaded an update but could not finish checking the file because `Get-FileHash` was unavailable inside the app. The complete Suite is now build **13.0.16.4**, shown in the top-left header, under the existing **13.0.16** release.

- **Reliable SHA-256 checks inside the app:** the updater and its file-replacement helper calculate SHA-256 directly, without depending on a PowerShell command module. Supported tool-update hash checks use the same approach.
- **Verification stays required:** signed release metadata, downloaded-file checksums, and protected-package verification remain in place. Files are not accepted merely because a download completed.
- **Earlier improvements included:** the full header build number, fresh requests through GitHub redirects, limited fetch retry, single update-status record, DDU repair, and resolved GPU log cleanup remain included.

**If an older copy downloads an update but does not install it, close the Suite and download the current V3 executable once.** The older updater cannot repair itself before it reaches file replacement. After the fixed copy is installed, subsequent launches use the repaired startup updater. **You do not need to rerun Personal Settings.**

### October 11 header and update-check maintenance - file 13.0.16.3

Build **13.0.16.3** added the full running build beside **PC OPTIMIZATIONS | V3** in the top-left header and refreshed update-check behavior. These changes remain included in **13.0.16.4**.

- **Visible build number:** the header reads the version from the running app, including the final maintenance digit. It keeps the existing header layout and remains readable when changing language.
- **Fresh update checks:** startup and manual checks request fresh release metadata with a unique query and no-cache headers, preserving the fresh request through GitHub release redirects. A temporary metadata-fetch failure gets one retry. The signed update feed uses a version-specific installer link to avoid stale installer redirects; signed-manifest and download-integrity checks remain in place.
- **A small support record:** each check replaces one `LastUpdateCheck.json` file with the latest check's result. These records do not accumulate into a history of logs.

The header and fresh-request changes improve update visibility and troubleshooting. The separate file-checking failure is addressed by **13.0.16.4**, described above.

### October 11 maintenance update - file 13.0.16.1

The first maintenance update added a GPU setup fix and cleanup of resolved GPU diagnostic logs. It used file/updater version **13.0.16.1** under the existing **13.0.16** release. Those changes remain included in **13.0.16.4**.

- **DDU configuration repair:** fixes GPU setup stopping with `DDU is not configured for the required NVIDIA cleanup options: PreventWinUpdate`. Before cleanup starts, the Suite repairs missing or stale values for its six required DDU options, preserves unrelated options, and reads the saved settings back to verify them.
- **Checks the settings DDU actually loads:** uses an existing shared DDU settings file when present, otherwise the selected DDU tool's portable settings file. A malformed, inaccessible, or unwritable configuration still stops the operation with a clear message before cleanup starts.
- **Accurate progress:** DDU configuration preparation is reported before cleanup begins. The reported `PreventWinUpdate` error stopped the affected run before DDU removed the installed driver; the clean driver package had been prepared, but driver removal and installation had not started.
- **Resolved GPU logs are cleaned up:** after a verified installation finishes without warnings and the temporary Windows Update state is restored, the Suite removes its resolved `install.log`, `GPU Activity.log`, and `GPU Last Error.json`. Successful GPU actions also stop adding routine entries to the support activity log.
- **Diagnostics that still need attention are kept:** warning/error runs, unresolved failures from other GPU actions, pending recovery work, and files that cannot be safely inspected remain available for support. Driver rollback records and recovery backups are preserved.
- **Standalone profile Apply keeps installation history:** a clean NVIDIA profile Apply can clear resolved profile diagnostics, but it does not discard the shared `install.log`, because a profile Apply does not establish that an earlier driver installation issue was resolved.

The DDU XML repair does not disable Windows Update permanently. GPU setup continues to use the Suite's separate temporary update protection and restoration. Updating the Suite alone does not reinstall a driver or apply PC settings. **Personal Settings does not need to be run again for this maintenance update.**

The GPU maintenance changes were checked with isolated settings and log fixtures, including stale/missing DDU options, shared/portable configuration selection, failed writes, retained warnings and recovery files, and successful cleanup. **No live driver reinstall was performed during these tests.**

### What changed

- **Six interface languages:** English, Spanish, Brazilian Portuguese, French, German, and Arabic. Choose a language from the top bar; the interface updates immediately and remembers the selection when the Suite is reopened.
- **Translations throughout the Suite:** navigation, buttons, setting descriptions, confirmations, status text, and PC Health Center share the selected language. Translated card text is searchable alongside the original English text.
- **Original layout retained:** the sidebar stays on the left and cards and window controls keep their familiar positions in every language. Arabic text receives its own font and text direction without mirroring the whole application.
- **Better fit for longer text:** adjusted header controls, card spacing, and compact-window wrapping prevent translated content from overlapping neighboring controls.
- **Readable fallback:** text without a matching translation remains in English. Hardware names, paths, commands, registry identifiers, and original technical output are preserved. Selecting a language changes interface text; it does not apply PC settings.
- **Aligned release and update versions:** the release remains **13.0.16**. The running build shown in the header, Windows file/runtime version, and signed updater version are **13.0.16.4**. Older public builds can detect the newer version, but an affected updater may require the one-time fresh download described above.

### Complete Suite included

The V3 download includes all eight workspaces: Optimization Suite, Windows Repair, GPU Studio, COD Config Installer, Debloat Tool, ISLC Setup, PC Health Center, and Socials. It retains the existing NVIDIA 617.42 profile, Application-controlled Preferred refresh rate, MPO defaults, VALORANT Checker & Repair, Personal Settings, Power Plan V2, Full System Cleanup, and prior fixes.

**You do not need to rerun TaC9 Personal Settings for this update.** Close an older Suite before opening the new download, or use **Check for Updates** in the app. Choose your preferred language in the top bar after updating.

### Validation

- Validated the real packaged language catalogs and interface behavior, including saved selection, Arabic layout, translated confirmations, and PC Health Center.
- Checked the full production executable through all eight native screens without executing maintenance actions, including the header receiving the actual full native version.
- Verified header visibility in 12 language/window-size combinations, including Arabic and the smallest supported window.
- Exercised update routing, same-release version detection, fresh requests, retry limits, invalid-download rejection, and the single status record using isolated fixtures.
- Reproduced the missing-command failure inside the actual compiled host and verified all three replacement hash functions with module loading disabled.
- Tested the repaired updater through a complete normal-startup update on a separate protected test copy: it downloaded the actual signed 13.0.16.3 public package, verified it, replaced itself, and restarted successfully without a manual update click.
- Verified protected package integrity, extraction, the signed update manifest, and upgrade detection from the previous public 13.0.16.0 and 13.0.16.1 versions.

### Download integrity

- App/release: **13.0.16**
- File/runtime/updater: **13.0.16.4**
- File: `TaC9-PC-Optimization-Suite-V3.exe`
- Size: **202157744 bytes**
- SHA-256: `564B6D5C6DD73EA7E5662D9E2B3A6CE62D3E20006A4D5E08C870813F45A478A5`

Download the V3 executable to use the Suite. `manifest-v2.json` is the signed metadata used by the app updater.

## V3 13.0.15 - October 6, 2026; updated October 7, 2026

This release brings the **617.42 NVIDIA Profile Inspector profile**, **MPO enabled during new driver-package setup**, and a **verified Application-controlled Preferred refresh rate** into the complete eight-workspace Suite.

### October 7 maintenance update - file 13.0.15.1

The existing **13.0.15** release now includes an automatic **MPO and fullscreen-optimization override reset on every Apply of the newer TaC9 Personal Settings**, for both normal and VALORANT-compatible profiles.

- Removes `OverlayTestMode` from `HKLM\SOFTWARE\Microsoft\Windows\Dwm` to restore Windows' default MPO behavior.
- Removes the older overrides `GameDVR_FSEBehaviorMode`, `GameDVR_FSEBehavior`, `GameDVR_HonorUserFSEBehaviorMode`, `GameDVR_DXGIHonorFSEWindowsCompatible`, and `GameDVR_EFSEFeatureFlags` from `HKCU\System\GameConfigStore`.
- Removes only the `DISABLEDXMAXIMIZEDWINDOWEDMODE` flag from executable entries in the current-user and machine `Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers` keys. Other compatibility flags, including Run as administrator and DPI settings, are preserved. An executable's entry is removed only when no meaningful flags remain.
- Captures a fresh backup on each run, verifies each registry change, treats already-default values as successful no-ops, and reports failures. If another tool reintroduces an override, the next Personal Settings Apply checks and removes it again.
- Restore recovers the saved values, registry types, and compatibility strings. Existing backups remain usable. Windows restart is requested when overrides were present.
- **Old TaC Settings and the separate optimization cards retain their existing behavior.** This reset is automatic in the newer Personal Settings flow, not an additional optional checkbox.

**To apply this reset, run the newer TaC9 Personal Settings and restart Windows afterward when requested.** This runs the selected Personal Settings profile, not only the reset. Updating or opening the Suite alone does not apply settings. Windows and the driver still determine when supported workloads use MPO and fullscreen optimizations.

The complete tested Suite is supplied as file/updater version **13.0.15.1**. Release title, tag, and displayed app version stay **13.0.15**. The signed update feed allows the previous public **13.0.15.0** build to detect this maintenance update.

### NVIDIA profile 617.42 across the Suite

- Replaces the previous bundled `617.14_.txt` default with the supplied `617.42.txt` export.
- Uses the same profile for automatic GPU driver setup, driver selection/reinstall workflows, GPU Studio's **Apply NVIDIA Profile Inspector**, the desktop Inspector package, and the Suite's cached default.
- A separately updated Inspector executable still uses the approved bundled profile. Exact retired Suite profile copies are replaced after the new copy is verified; modified user exports are preserved.
- The profile's Preferred refresh rate entries now use Application-controlled for the global Base Profile, Black Ops 7, Marvel Rivals, and 3DMark Steel Nomad.
- Keeps global ReBAR enabled and Black Ops 7 ReBAR disabled. The existing BO7 enable/save, disable/save, and final readback sequence remains in place.
- The driver installer continues to select a compatible driver. The profile filename does not force driver 617.42 onto unsupported hardware.

#### Other settings changed in the supplied export

All 7,978 profile blocks and their executable mappings are retained. In addition to the four Preferred refresh rate changes above, the supplied export adds these explicit profile settings:

| Profile | Added settings |
| --- | --- |
| Fortnite | Prefer maximum performance; DLSS Performance-to-Ultra Performance override On; latest available Frame Generation preset; fixed 6x and dynamic up-to-6x count values. Frame Generation forced mode and fullscreen-menu detection remain N/A; these entries alone do not mean Frame Generation is enabled. |
| VALORANT | Prefer maximum performance; CUDA Force P2 State Off; ReBAR options value 1 and size limit 16 GiB. |
| Call of Duty: Modern Warfare 4 | CUDA Force P2 State Off. |
| GOG | RTX HDR Allow value 0 and G-SYNC application mode Force Off. |

Exact additions in the export, for review:

- Fortnite: `0x10308298=0`, `0x104596a1=0`, `0x104d6667=5`, `0x10562d0f=5`, `0x1057eb71=1`, `0x10afb76c=1`, `0x10e41df1=0x00ffffff`.
- VALORANT: `0x000f00bb=1`, `0x000f00ff=0x0000000400000000` (64-bit), `0x1057eb71=1`, `0x50166c5e=0`.
- Call of Duty: Modern Warfare 4: `0x50166c5e=0`.
- GOG: `0x1077a11a=0`, `0x10a879cf=1`.

These are the supplied profile values; support and behavior depend on the driver, GPU, and game. No other profile setting values or executable mappings changed between the old and new exports.

### MPO stays enabled in new driver packages

- NVCleanstall's **Disable Multiplane Overlay (MPO)** option is now explicitly unchecked and its checkbox state is verified.
- The GPU setup instructions and bundled checklist now match that choice.
- This changes how the Suite prepares a new driver package. Updating the Suite or applying the Inspector profile alone does not reverse an MPO registry override left by an earlier installation or another tool. Separate Windows MPO controls are unchanged.

### NVIDIA Control Panel Preferred refresh rate

- Explicitly saves **Preferred refresh rate = Application-controlled** through NVIDIA's settings API instead of relying only on the imported text profile.
- Applies the final value after Profile Inspector finishes its background Apply step and closes. Existing Control Panel windows are closed before the settings commit so reopening shows the saved settings.
- Updates both the base profile and active global profile, without changing the selected global profile or unrelated settings.
- Reloads NVIDIA settings in a fresh session and verifies the saved value. A failed write/save or a readback of Highest available prevents a false success result.
- Applies through automatic driver setup, reinstall/rollback setup, GPU Studio's standalone profile Apply, and the manual profile-apply step.
- Driver installation checks the value again after monitor setup, including resumed runs whose profile was already marked applied by an older build.
- A skipped OpenGL GPU selection does not skip this refresh-rate correction. The result and progress log show the verified setting.
- This is the **Manage 3D settings** preference. Existing desktop resolution, monitor Hz, and custom-resolution preservation behavior are unchanged.

### Included fixes and complete Suite

Includes the OpenGL GPU-selection fix already delivered in file 13.0.14.1: when the installed GPU cannot be identified reliably, its existing/default OpenGL choice is kept, a setup note is recorded, and the remaining profile steps continue. Genuine profile write/save failures still report an error.

The full Suite remains included: Windows optimization controls and Personal Settings, Windows Repair, GPU Studio, COD Config Installer, Debloat Tool, ISLC Setup, PC Health Center, and Socials. The VALORANT checklist, Power Plan V2, Full System Cleanup, custom-resolution handling, and previous COD fixes are retained.

### Update and apply

Use **Check for Updates** in the Suite or download `TaC9-PC-Optimization-Suite-V3.exe` below. The app and release display **13.0.15**; Windows file properties and the signed updater use **13.0.15.1**. Earlier public builds, including file 13.0.15.0, detect this as a newer version.

To apply the new NVIDIA profile and Preferred refresh rate to an existing driver, close games and open **GPU Studio > Apply NVIDIA Profile Inspector**. A driver reinstall is not needed for those two changes. Automatic driver setup also applies them; the unchecked MPO option takes effect when preparing a new driver package.

Updating the Suite by itself does not apply settings. GPU Studio applies the NVIDIA profile and refresh preference. To remove the older MPO/fullscreen-disable overrides, run the newer **TaC9 Personal Settings**; the reset runs automatically with that profile, then restart Windows when requested.

### Verification

Validated the supplied profile's exact bytes, cached/default replacement, preservation of user exports, and BO7 settings. Mocked NVIDIA tests cover existing/missing settings, separate base/global profiles, fresh-session persistence, failed saves/readbacks, OpenGL fallback, background-Apply ordering, and resumed driver runs. The full package passed integrity/extraction checks and native startup/navigation across all eight workspaces.

The maintenance update also passed isolated Personal Settings tests covering normal/VALORANT profiles, repeated Apply runs, reintroduced overrides, exact restoration, old backups, and access/write/readback failures. The packaged helpers matched the tested source, and the full executable passed native startup across all eight workspaces. No live Personal Settings Apply, driver reinstall, or live NVIDIA profile application was performed during release verification. These checks do not certify every GPU/driver combination.

### Download integrity

- Application: `TaC9-PC-Optimization-Suite-V3.exe`
- File version: `13.0.15.1`
- Size: `201431008` bytes
- SHA-256: `C84EAF17AD52E6708B7FC0C4312B4EE82052F6E7CC15FB3F5CB76B81D12E5BC8`
- Bundled profile SHA-256: `58B8859112FBA87B5923133B19F9A707D3C0E5C3649CA0387662D76BADF97D97`

V3 is the only application download. `manifest-v2.json` is the signed update feed required by the Suite and official downloader.

## V3 13.0.14 - September 22, 2026; updated September 23, 2026

This update replaces the Suite's default NVIDIA Profile Inspector configuration with the new **617.14 profile** for the NVIDIA driver update. It is the complete eight-workspace Suite.

### OpenGL selection fix - file 13.0.14.1

- Handles a missing OpenGL rendering GPU setting during NVIDIA profile setup. When the installed GPU can be identified reliably, the Suite creates the setting, saves it, and verifies it through a newly loaded NVIDIA profile session.
- If the driver cannot provide a usable GPU selection, the Suite leaves NVIDIA's existing/default selection unchanged, records a setup note, and continues the remaining profile and monitor steps.
- Applies to automatic driver setup, reinstall workflows, and **Apply NVIDIA Profile Inspector** in GPU Studio. Profile write/save failures still report an error.
- Keeps the approved `617.14_.txt` profile unchanged. The complete eight-workspace Suite is included.

This updates the existing **13.0.14** release. The signed updater uses **13.0.14.1** so the previous build detects the update.

### NVIDIA profile update

- Uses the new `617.14_.txt` profile for automatic GPU driver setup, reinstall workflows, and **Apply NVIDIA Profile Inspector** in GPU Studio.
- Uses the same bundled profile when preparing the desktop Inspector package and refreshing the Suite's saved profile cache.
- Replaces older cached Suite defaults even when their tracking record is missing or outdated. A separately updated Inspector tool cannot substitute its own older profile.
- Removes the previous bundled default. Desktop refresh removes only exact copies of retired Suite exports, preserving modified files and users' other profile exports.
- Retains the installed-GPU OpenGL selection and BO7 ReBAR handling. The new export enables global ReBAR and disables it for the BO7 profile; the BO7 refresh verifies its final value without changing the global value.

The profile contains **7,978 profile entries**. The approved Inspector engine, GPU compatibility checks, driver rollback protections, and display/custom-resolution handling remain in place. The driver installer continues to select a compatible driver; this profile update does not force a driver version onto unsupported hardware.

### Install and apply

Use **Check for Updates** in the Suite or download the V3 executable below. The app and GitHub release display **13.0.14**; Windows file properties and the signed updater use **13.0.14.1**.

After updating, open **GPU Studio > Apply NVIDIA Profile Inspector** to apply the new profile to an existing NVIDIA installation. Automatic driver setup also uses the new profile. Updating the Suite by itself does not apply GPU settings. **Personal Settings does not need to be run again for this update.**

The VALORANT checklist, Personal Settings choices, Full System Cleanup, COD installer, and all other Suite workspaces are included.

### Verification

Verified missing-setting creation, unavailable/ambiguous GPU fallback, persisted-setting readback, continuation and warning reporting with simulated NVIDIA responses, the supplied file's exact bytes and complete profile structure, profile selection and cached-default migration, tool refresh and preservation of user exports, BO7 mappings/refresh fixtures, the signed updater, protected package integrity, and full-Suite native startup/navigation. No live driver reinstall or profile import was performed for this release verification; this is not a benchmark or certification of every driver/GPU combination.

### Download integrity

- Application: `TaC9-PC-Optimization-Suite-V3.exe`
- File version: `13.0.14.1`
- Size: `201416192` bytes
- SHA-256: `03447AD216914BB395A3709A7297AED2C30D67FE98F91A9980763C40DB7718E3`
- Bundled profile SHA-256: `A104E72E6D21AE7EC5391AAEDB4868471B1510B29C6E6CBC9D37FC5E369F8F3E`

V3 is the only application download. `manifest-v2.json` is the signed update feed used by the Suite and the official download script.

## V3 13.0.13 - September 21, 2026

This release adds **VALORANT Checker & Repair**, introduces the new reviewed **TaC9 Personal Settings** flow, and brings **Full System Cleanup** into the Windows command center. The original profile remains available as **Old TaC Settings**. This is the complete eight-workspace Suite.

### VALORANT checklist update - file 13.0.13.1

- Adds a clear checklist for all 19 checks, with **Current state** and **What to do** for each result.
- Shows **Ready**, **Needs attention**, **Unconfirmed**, and **Information** counts, with items needing attention first and passing checks still visible.
- Separates protections running now from disabled, missing, unknown, or restart-pending settings. Green checkmarks appear only for verified passing results.
- Adds searchable results and expandable check details, plus a compact layout for smaller windows.
- Marks previous results as out of date while rechecking and waits for fresh results before repair or restore can be used.
- Preserves the existing repair eligibility checks, separate backup, and complete eight-workspace Suite.

This updates the existing **13.0.13** release. The app and release continue to display **13.0.13**, while Windows file properties and the signed updater use **13.0.13.1** so the earlier build detects the update. Personal Settings does not need to be run again for this checklist update.

### VALORANT Checker & Repair

- Open the checker from the Windows command center or Windows Repair. Checking the PC reads its current state without applying Personal Settings.
- Inspect Windows version, UEFI, Secure Boot, TPM 2.0, CPU virtualization, VBS, Memory Integrity, available DMA protection evidence, boot settings, Windows security components, and installed Vanguard services.
- Distinguish protections running now from settings awaiting a restart, firmware changes, missing components, and checks Windows could not confirm.
- Use **Fix Windows Settings** for eligible Windows changes. It can enable supported VBS/Memory Integrity settings, repair supported boot options, and make already-installed disabled HV Host and Vanguard user services available to start when needed.
- Repairs save a separate backup and verify the changes. **Restore Repair Backup** restores the settings changed by that repair, subject to current security and system checks.
- A stopped Vanguard service is not automatically treated as broken: optional Vanguard on-demand mode is accounted for.
- The result identifies manual follow-up. Firmware settings, incompatible drivers, missing Vanguard, managed security policies, and stripped Windows components may require separate action. Boot changes are skipped if drive encryption protection is active or cannot be confirmed.
- Restart when requested, recheck, and launch VALORANT to verify the result. A completed check is not a verified game launch; Vanguard can impose additional requirements.

### New TaC9 Personal Settings

- The new profile replaces the default Personal Settings apply flow. **Old TaC Settings** keeps the original profile with separate choices, backups, and restore controls. Individual cards, services, and advanced controls remain available.
- Keeps the complete **TaC-_-9 Power Plan V2**, Game Mode, supported hardware GPU scheduling, input/menu/accessibility-shortcut preferences, supported RSS and TRIM, and the selected service settings.
- Adds an explicit **Windows Search: Enable / Disable** choice, with saved preference and restoration of its previous startup and running state.
- Adds reviewed activity-history, advertising, tailored-experience, diagnostic, typing/inking, contact-dictionary, feedback, and device-name privacy settings.
- Disables peer-to-peer update sharing while preserving ordinary Windows Update downloads. Sets installed Maps Broker to Manual.
- Adds supported Widgets, Notepad AI, and Recall controls; supported Brave analytics opt-outs; PowerShell telemetry opt-out; and reduced window/taskbar animations. Availability depends on the installed Windows edition, build, and applications.
- The **Do you play VALORANT?** selector remains editable in both profiles. Saved choices and edits survive background refreshes.
- The normal profile disables the selected Hyper-V services; the VALORANT choice preserves enabled startup modes and makes disabled targets available without forcing every guest service to run.
- Corrects handling of the per-user print workflow service: configure its persistent template, handle current instances where permitted, and report when sign-out or restart is needed.
- Reports unsupported or absent settings as skipped, preserves ordered progress, and verifies applicable changes. The new profile does not automatically run DISM/SFC, runtime installers, network resets, or cleanup.

The selected printing services disable printing in both profile choices. Turning off Recall can delete its saved snapshots; restoring settings cannot recover that history. Applying the new profile does not automatically undo unrelated settings previously applied with Old TaC Settings or other tools.

### Standalone Full System Cleanup

- Adds a dedicated review-and-run tool in the Windows command center and removes the old cleanup card from the Windows card list.
- Covers temporary files, Prefetch, update/download caches, error reports, DirectX/NVIDIA/AMD shader caches, supported browser caches, Store cache reset, Recycle Bin, and Windows Disk Cleanup.
- Preserves recent temporary files, locked files, links/junctions, and active Suite files. Running browsers and active or unconfirmed update work are skipped.
- Restores update services it temporarily stopped, without changing their startup modes. Reports completed, skipped, retained, and failed categories separately.
- This new cleanup tool runs only when selected and confirmed. It is separate from the new Personal Settings profile; Old TaC Settings retains its legacy behavior. Deleted files and emptied Recycle Bin contents cannot be restored by the Suite; games may rebuild shader caches afterward.

### Included previous fixes

The prior default NVIDIA profile, GPU Studio profile-apply fix, per-monitor scaling improvements, custom-resolution handling, BO7 Battle.net shader-cache cleanup, and existing Suite tools remain included.

### Install and verification

Close the previous Suite, download the V3 executable below, or use **Check for Updates**. The app and release display **13.0.13**; Windows file properties and the signed updater use **13.0.13.1**. Protected tools still require a paid key.

Verification covers simulated Windows check/repair/restore cases, UI and routing tests, existing-profile preservation, complete-package integrity/extraction, native startup, and navigation. Tests do not apply maintenance settings to the development PC and do not constitute a VALORANT launch test on every supported system.

### Download integrity

- Application: `TaC9-PC-Optimization-Suite-V3.exe`
- File version: `13.0.13.1`
- Size: `201409776` bytes
- SHA-256: `5B4195EE90E119AEB494FE38DE090244CF8FB1A84FC7210C628B7284502E493C`

V3 is the only application download. `manifest-v2.json` is the signed update feed used by the Suite and the official download script.

## V3 13.0.12 - September 19, 2026

**The Suite now uses the new TaC9 NVIDIA profile for automatic GPU setup and Apply NVIDIA Profile Inspector in GPU Studio.** This update also fixes the old-driver backup error when applying a profile and improves per-monitor scaling override.

The displayed version stays **13.0.12**. This download has file version **13.0.12.4** and includes the earlier 13.0.12 fixes.

### NVIDIA profile

- Replaced the old bundled profile with `best.txt`. Automatic GPU setup, driver reinstallation and GPU Studio's profile-apply button use the same new file.
- Existing installations refresh their saved Suite profile, so an older cached copy cannot keep taking priority. Updating the Inspector tool also cannot bring back the old default profile.
- Fixed **“GPU hardware differs from the saved backup”** blocking a standalone profile apply. That action checks the currently installed NVIDIA hardware and driver; it no longer needs a matching previous-driver record. Driver installation and rollback keep their separate checks.
- Kept the Black Ops 7 ReBAR refresh, ending with an explicitly saved Disabled setting for BO7. The refresh leaves global ReBAR unchanged and now handles a profile where that BO7 setting was not already present.
- The OpenGL GPU choice still adjusts to the GPU in each PC.

### Display scaling

- Fixed missing scaling-override targets after installing from Microsoft Basic Display Adapter.
- Improved monitor matching for displays without a text serial number and applied the override after the final resolution and color changes.
- Native-resolution displays use the normal Override setting. Custom resolutions keep Full-screen scaling with **Override the scaling mode set by games and programs** unchecked.
- Restart Windows normally after GPU setup so NVIDIA loads the saved scaling override.
- Unconfirmed monitor changes remain visible in the operation log instead of being reported as verified.

### Earlier fixes included

- BO7 Battle.net shader cleanup recognizes `Call of Duty\_retail_\cod25\shadercache` and corrects an outdated saved path within the same game installation. Missing folders and failed cleanup have separate results.
- Fixed false fullscreen/latency warnings and improved verification of Personal Settings changes.
- Advanced dropdowns show current Windows values and refresh after individual changes.
- VALORANT Personal Settings applies the reviewed optimizations and selected service changes while retaining its security and service exceptions.

### Get the update

Use **Check for Updates** in the Suite, even if it already displays 13.0.12, or [download TaC9 V3 for Windows](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.12/TaC9-PC-Optimization-Suite-V3.exe). Check **Properties > Details > File version** for **13.0.12.4**.

### Validation

Profile selection, stale-cache replacement, standalone profile checks, BO7 refresh and scaling policy were tested with isolated files and simulated Windows/NVIDIA calls. Package integrity, extraction and the signed in-app update path were verified. These checks do not replace testing the applied scaling setting on an affected customer PC; no live driver reinstall or display change was performed for this build.

### Download integrity

- File: `TaC9-PC-Optimization-Suite-V3.exe`
- File version: **13.0.12.4**
- Size: **201,202,176 bytes**
- SHA-256: `A1D39B644DD510AE620F2B4B7D320BFD0B471D6B9F157197034FE19C3C38BD22`
- Internal package integrity verified. The executable is not Windows Authenticode-signed.

## V3 13.0.11 - September 13, 2026

Fixed GPU setup stopping at 11% with **“The detected GPU changed during driver selection”** on PCs using Microsoft Basic Display Adapter or starting without an NVIDIA driver.

- Driver selection now checks the NVIDIA hardware identity rather than relying on the displayed GPU name.
- The Suite waits for NVCleanstall's compatible driver list to finish loading before selecting a driver.
- Fresh installations can continue without an old NVIDIA driver record. Microsoft's display driver is never saved as the rollback version. A valid existing previous-driver record is kept.
- Hardware and driver-package compatibility checks remain in place. A real mismatch still stops installation before cleanup.

The custom resolution and refresh-rate fixes, per-monitor scaling, GPU profile setup, COD installer improvements, individual Windows tweak controls, and Power Plan V2 from 13.0.10 are included.

### Get the update

Use **Check for Updates** in the Suite, or [download TaC9-PC-Optimization-Suite-V3.exe](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/download/v13.0.11/TaC9-PC-Optimization-Suite-V3.exe). The version is **13.0.11**, with file version **13.0.11.0**. V3 is the only app download in this release. The accompanying `manifest-v2.json` is used automatically by the updater and points directly to the V3 executable. Previous releases remain available.

### Validation

The GPU identity and driver-list regression fixture passed 540 assertions in Windows PowerShell 5.1. The existing driver-choice checks passed 86 assertions, first-install workflow checks passed 304, and driver-record checks passed 96. These tests use simulated hardware and driver operations; they do not represent a fresh driver installation on an affected customer PC. Package integrity, extraction, and private-data checks passed.

All eight screens passed the packaged app's startup check. The signed update feed passed the app's updater checks, including an upgrade from 13.0.10.3. No maintenance actions were run during these checks.

The repository screenshots retain their existing disclosures. The GPU Studio screenshot posted in Discord shows the packaged 13.0.11 interface in its test harness; it does not show a completed driver installation.

### Download integrity

- File: `TaC9-PC-Optimization-Suite-V3.exe`
- Size: 201,267,568 bytes (approximately 191.9 MiB)
- Signed update manifest and internal package integrity; the executable is not Windows Authenticode-signed.

SHA-256 for the executable:

```text
75C8CE696146EA164545FDC1A3454E9388011E175003ADF6B1F96EE7F9F69308
```

## V3 13.0.10 - September 11, 2026

This release brings the recent 13.0.9 maintenance updates together in one download: custom-resolution support, GPU setup fixes, the COD folder button and CPU worker selection, Windows tweak controls, and Power Plan V2.

### GPU installation and display settings

- **Fresh NVIDIA installs no longer require an old driver.** Auto Install and Choose Driver can run when verified NVIDIA hardware is using Microsoft Basic Display Adapter or has no driver installed. Microsoft’s driver version is never saved for rollback. The normal package, DDU, driver, Control Panel, profile and display steps still run.
- **Keep your custom resolution and refresh rate.** Before DDU starts, the Suite reads each monitor's current mode and available custom timing. After the driver installation, it restores supported custom modes at the same refresh rate instead of replacing them with the monitor's native resolution or highest refresh rate.
- **Correct scaling for custom resolutions.** Custom modes use Full-screen scaling with **Override the scaling mode set by games and programs** unchecked. Each monitor is handled separately.
- **More compatible display setup.** Improved refresh-rate fallback, duplicated-display handling, and NVIDIA color-setting support. Optional settings that cannot be applied or confirmed appear as notes, without stopping a completed driver installation.
- **Optional NVIDIA leftovers no longer block installation.** Remaining companion registrations, such as NVIDIA Video Effects, are reported while the clean-driver install continues. Required driver, package, DDU, Control Panel and profile checks still run.
- **Fixed background NVIDIA setup.** Corrected Control Panel first-launch initialization and Profile Inspector's Apply step. The Black Ops 7 profile gets an explicit ReBAR enable/apply/disable/apply refresh, ending disabled for BO7 while leaving global ReBAR unchanged.
- **Removed saved installation checkpoints.** An old unfinished run no longer blocks a fresh installation. The Suite still prevents two driver installs from running at once.
- **Fixed previous-driver record replacement.** Installs keep one small record of the previous driver version and GPU identity. Roll Back Driver uses that version through the usual NVCleanstall and DDU process. This fixes failures caused by older full-backup files.

Custom display information is held only for the current installation. Unsupported timings or uncertain monitor matches are reported; the Suite does not claim an unconfirmed display change succeeded. Keep the Suite open while installation is running.

### COD Config Installer

- **Open Config Folder** takes you straight to the selected game's existing configuration folder. If it does not exist yet, the Suite asks you to launch the game once.
- **CPU worker selection is automatic.** The installer reads physical cores, not logical threads. Regular supported CPUs use physical cores minus one; supported Intel hybrid CPUs use performance cores minus one.
- **AMD dual-CCD rules:** supported 16-core configurations use 7 workers, 12-core configurations use 5, and 10-core configurations use 4. The value stays within the game's 1–16 range.
- The detected worker count appears in the installer. BO7's two config files get the same value, and the written files are verified. MW4 uses the same CPU policy.

### Windows settings and power plans

- **View settings is back.** See each tweak's current value, target and status, with individual Apply and Restore controls.
- **Faster individual tweaks.** Applying one setting avoids repeated engine startup and unnecessary refreshes of every settings card.
- **TaC-_-9 Power Plan V2** includes the AC idle-threshold correction that restored C6 residency on the test PC. Personal Settings applies V2. The Original power plan remains a separate option, and repeated application reuses the existing plans.
- The earlier DISM/SFC reporting fixes are included: clean scans, repaired corruption, remaining corruption and unverified results are kept distinct, and the live result agrees with the final summary.

### Get the update

Use **Check for Updates** inside the Suite, or download **TaC9-PC-Optimization-Suite-V3-r3.exe** from this release. Existing V2-named update links continue to work.

Protected tools require a paid key. COD Config Installer and Socials do not require a key.

### Validation

The original release included automated checks for custom display preservation, GPU workflow decisions, COD file installation, CPU detection, individual settings and the updater. Its display validation used a read-only capture; the custom-resolution correction below adds results from a fresh driver installation.

The current package also fixes a blank refresh-rate list after restoring a custom resolution. It saves the original NVIDIA timing, restores any monitor positions moved by NVIDIA's timing test, and checks that the custom resolution is saved and selectable. Custom resolutions keep Full-screen scaling with Override unchecked.

This correction was tested on a fresh driver installation with a 2306 × 1440 custom mode at 540 Hz. NVIDIA Control Panel showed the custom mode and a selectable 540 Hz entry. The correction passed 294 display checks, 23 installer-flow checks, and the packaged app's eight-screen startup check. Other monitor and driver combinations still depend on supported timings and successful verification.

The Windows command-center icons are now centered inside their boxes. Their animated borders keep working without pushing the symbols upward. The layout was checked at three window sizes, and the local packaged build passed all eight startup screens.

The first-install correction passed 304 staged workflow checks and 96 driver-record checks, including successful starts without an NVIDIA driver and rejection of invalid packages or failed cleanup. These checks used mocked driver and display operations; they do not represent a physical driver reinstall on every supported PC. The published package passed integrity, extraction and all eight startup-screen checks.

The visible version remains 13.0.10. Internal revision 13.0.10.3 lets existing installations receive these corrections through the signed update feed under the same release.

SHA-256 for the current `TaC9-PC-Optimization-Suite-V3-r3.exe`:

```
7685A3CA22928729DB4B73FB96B375356C650DEAAE73D9057072A0B8AF7E6C9E
```

SHA-256 for the original V2/V3 compatibility executables retained in this release:

```
490863F57E854DB9424B6D91A51CE4E05F29442F436997FBD51FB3A0F14E7B04
```

## V3 13.0.9 - September 9, 2026

**Clearer DISM and SFC repair results.**

- SFC now reads Windows output correctly when it contains Unicode padding or line breaks, so repaired files and clean scans are recognized in the live result.
- The final summary uses the current run's verdict. An older log cannot turn an unreadable result into “no repairs needed.”
- DISM runs ScanHealth before RestoreHealth to establish whether corruption was present. This adds scan time and allows a clean scan to be distinguished from a completed repair.
- Corruption that remains, failed scans, and unverified results finish with a warning. A successful process exit alone is not treated as proof that no repair was needed.

The combined repair still runs DISM and SFC automatically from one selection. Protected tools require a paid key.

Update with **Check for Updates** or download the latest V3 executable.

SHA-256 for either executable:

```
9F26E2F950E964519A3E880E261454C1459096BCF210DE1A5411A3C93B8D07CD
```

## V3 13.0.8 - September 8, 2026

**Removed the automatic NVIDIA Control Panel preview step.**

GPU setup no longer launches NVIDIA Control Panel to change its legacy image-preview option. That automation and its preview-status fields have been removed completely.

Driver installation, the NVIDIA profile, OpenGL GPU selection, output-color checks, and scaling-override persistence remain included. The separate NVIDIA Control Panel button still opens it when selected manually.

The checkpoint and display fixes from 13.0.7 are included. Restart and use Continue when prompted. Protected tools require a paid key.

Update with **Check for Updates** or download the latest V3 executable.

SHA-256 for either executable:

```
C6FCF0FE8380F1970D425EC5ECBB32BA71DA8E5A87DAF33D0C8DE3129A13603E
```

## V3 13.0.7 - September 8, 2026

**GPU checkpoint, display-target, and color-verification fixes.**

- A completed driver installation no longer requires a full monitor-recovery snapshot. A mismatch between NVIDIA display targets and Windows monitor identities could previously stop this final step after the driver and Suite settings were installed.
- Continue can now save a missing final checkpoint without repeating an already-completed driver installation. It still requires the saved installation results to confirm that the driver, Control Panel, profile, and display-setting steps finished.
- Restart verification checks the installed driver and NVIDIA profiles. Display settings are applied during installation; this check does not claim to reverify every monitor setting after restart.
- Duplicated displays now include each NVIDIA output target when applying color settings, rather than assuming one target per Windows display name.
- Output-color setup tries supported 10-bit RGB/full-range output, falls back to 8-bit when needed, and reads back the format, range, bit depth, and NVIDIA/user selection policy. A successful request with the default policy still active is no longer reported as applied.
- Scaling override is saved and read back after the other display changes, so later mode/color calls cannot overwrite that save. Restart Windows to load the persisted setting. Registry verification does not by itself prove the current Control Panel checkbox state.
- Unverified color settings or scaling-override saves leave the display step incomplete. Continue can retry it without repeating completed driver steps.
- The small previous-driver record and working GPU progress Close / Show GPU progress controls from 13.0.6 remain included.

If an installation stopped at the final monitor-identity checkpoint, update the Suite and use **Continue**. Follow its restart prompt, then use Continue again for the driver/profile checks. If Continue is unavailable, keep the saved checkpoint and contact support rather than starting another cleanup.

Automated tests cover duplicated-target mapping, color read-back failures, and checkpoint continuation. The current fix has not been visually verified on every monitor/capture-card combination.

NVIDIA-only. Rollback requires internet access and a compatible available driver package. Protected tools require a paid key.

[GPU installation and rollback guide](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/blob/main/docs/GPU-ROLLBACK.md)

SHA-256 for either executable:

```
4A11726BEA66944ED294087241B3739E4B2315EEF30FDFEBD87D78664F0253A4
```

## V3 13.0.6 - September 8, 2026

**Faster previous-driver saving and a working Close button in GPU progress.**

- Auto Install and Choose Driver now save a small record of the installed NVIDIA driver version and GPU identity before cleanup. This step no longer exports driver files, downloads a recovery installer, or copies NVIDIA apps, profiles, and display settings.
- Only one previous driver record is kept. A replacement is verified before the old managed backup is deleted. Failed saves keep the previous record, and Continue or Roll Back never overwrite it.
- Roll Back Driver still prepares the saved previous version with NVCleanstall, verifies the package before DDU, and installs it with the Suite settings. If the driver record or package cannot be verified, cleanup stops.
- **Close** now hides the GPU progress window while the operation continues. Use **Show GPU progress** to bring it back. Keep the Suite itself open until the operation finishes.

The small record is a version reference, not an offline driver package. Rollback requires internet access and an available compatible NVIDIA driver package. Downloading, preparing, cleaning, and installing the driver still take time. The Suite continues checking the installed driver and its applied settings after installation and restart.

Protected tools require a paid key. Update through **Check for Updates** or download the latest executable. Both EXE names contain the same V3 build.

[GPU installation and rollback guide](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/blob/main/docs/GPU-ROLLBACK.md)

SHA-256 for either executable:

```
FFF23BCB9A63C9DFCA719FEDA518AFB16D5ABE50184C10AC49BC0E3BBD9A4ABD
```

## V3 13.0.5 - September 8, 2026

**Roll Back Driver is now available in GPU Studio.** If you want to return to the driver you had before your last Suite install, the Suite can prepare that version with NVCleanstall, remove the current driver with DDU, and install the previous one using the normal Auto Install process.

- **Automatic backup before installation.** Auto Install and Choose Driver save and verify the current GPU setup before cleanup starts. If the required backup cannot be completed, the Suite stops before DDU.
- **One saved backup.** A new normal install replaces the old backup only after the new one passes verification. A failed backup keeps the previous one. Rollback and Continue keep the existing backup.
- **Previous version checked before cleanup.** The saved driver version and detected GPU must match a compatible package. An unavailable or invalid package stops the process before driver removal.
- **Suite settings after installation.** The workflow checks NVIDIA Control Panel, applies the supplied Profile Inspector profile and display settings, and verifies the result after a restart.
- **Better recovery from interruptions.** Continue can finish the last verification step, and rollback can be retried after a restart if an installation was interrupted. Active installers block a competing rollback.
- **Clearer restart checks.** NVIDIA's own default profile entries can return after a restart. Verification accepts those confirmed defaults while still rejecting missing or changed expected settings.

The driver workflow remains NVIDIA-only and requires administrator access, internet access for preparation, and a supported driver package. Rollback installs the previous driver with the Suite's settings; it does not restore every old custom setting, every NVIDIA app, or a Windows image. It keeps one previous setup, not a history of every driver version.

The existing Choose Driver control and Steam support for the BOPS7 configuration remain included. Paid keys are required for protected Suite tools.

[Read the GPU installation and rollback guide](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/blob/main/docs/GPU-ROLLBACK.md).

Use **Check for Updates**, reopen the Suite to run its startup update check, or download the latest V3 executable. Both EXE names in this release contain the same V3 build; the V2 filename keeps older update links working.

SHA-256 for either executable:

```
5EAD02C1C0B0CA1A4ACA396B49DCDB6DDD633B7883F05A3771A99500563AB345
```

## V3 13.0.1 - September 7, 2026

[Download V3 13.0.1](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/tag/v13.0.1). Build **00DFEE29**.

### CPU Sensor Validation and Diagnostics

- Check whether the CPU provider's hardware-access module loaded, with read-only Ryzen register checks that preserve the actual success/failure result.
- Show affected readings as **Unavailable** when access fails instead of accepting zero-filled clock/power values or a derived 1.550 V VID as valid live data. A genuine zero remains valid when the underlying read succeeds.
- Keep invalid samples out of Current/Min/Max/Average statistics while retaining previously valid history and independent working sensors.
- Show a clear CPU access-failure notice and include CPU identification, provider version, module state, and read results in exported health diagnostics.
- Detect installed PawnIO support older than the bundled/tested 2.2.0 and offer the existing user-confirmed setup flow. Nothing installs automatically, and Windows security settings are not changed.

### Verification and Scope

The release passed 52 CPU validation assertions, including live checks on a Ryzen 9 9950X3D; browser tests for failure/recovery, statistics, export, and two viewport sizes; and the packaged native UI/sensor checks across all eight workspaces, including 1080p and scaled layouts. Download and startup-update regression tests passed with the signed 13.0.1 manifest in Windows PowerShell 5.1 and PowerShell 7, including legacy download compatibility. Maintenance actions and sensor installation were not executed by those tests.

Sensor availability depends on the processor, firmware, and monitoring provider. This release adds Ryzen register-read validation and checks Intel module availability; individual Intel register validation is not included. Use the optional CPU sensor setup when offered, then reopen the suite. Restart Windows only if requested, and keep Windows security protections enabled.

### Updating

Use **Check for Updates**, reopen a suite version with startup update checks, or run the existing PowerShell download command. The signed feed delivers 13.0.1.0 as newer than 13.0.0.0. Both release EXE names contain the same V3 build; the V2-named asset preserves older updater compatibility. Previous public releases remain unchanged. This release does not change the V3 visual design.

SHA-256 for either executable:

```text
2E7B938106A762D0E902C5E82AAA17246CEC86AFE956290DDB3F4F328C1AE25A
```

TaC9's internal release signature is separate from Windows Authenticode. This executable is not Authenticode-signed.

## V3 13.0.0 - September 7, 2026

[Download V3](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/tag/v13.0.0). Build **01589DA9**.

### Visuals and Readability

- Full-screen startup with the rotating TaC9 emblem, assembling silver chassis, improved blue/gold lighting, and a smoother outward transition into the suite.
- Startup progress remains visible until the outward transition starts. The native window waits for its first composed frame before becoming visible.
- Larger, clearer text, hover-driven trim animation, and content-aware scrolling. Active progress trims continue while verification is pending.
- Corrected dashboard/sidebar clipping at 1080p and common scaled sizes; the health trend reserves space for its full time axis.

### Expanded PC Health Center

- Current, Min, Max, Average, Source, and State across supported sensor tables.
- Device filters for CPU, GPU, RAM, motherboard, and storage, combined with reading-type filters.
- Temperature, voltage, wattage, clock/effective-clock, utilization, fan/duty, electrical-current, transfer-rate, RAM-activity, and GPU-memory sections where exposed.
- Measured motherboard CPU Vcore appears in the CPU group when available. Requested VID and memory-controller voltages retain their distinct labels.
- Shared sensor acquisition prevents an older health snapshot from erasing a newer GPU hotspot reading.
- CPU-support diagnostics distinguish missing driver, elevation, blocked access, limited coverage, and restart-required states. Optional **Set Up CPU Sensors** uses the original signed PawnIO 2.2.0 installer only after confirmation; reopen TaC9 afterward.
- Missing readings remain unavailable, never estimated. Sensor support varies by hardware, firmware, and provider. No promise of every sensor on every CPU or RAM module.

### GPU Error and Operation Status

- Fixed the process-inventory variable collision that reproduced `Cannot find an overload for "Add" and the argument count: "1"` with GPU-Z and regex-matched HWiNFO process names.
- Fixed the retained GPU workflow's status-callback parameter compatibility.
- Failed operations preserve their last percentage, mark untouched stages **Not run**, and remove the active restart warning. Only accepted successful completion reaches 100%.
- Added local GPU error diagnostics for troubleshooting; logs remain private.

### Installing and Updating

The repository URL and short PowerShell command are unchanged. The current downloader saves `TaC9-PC-Optimization-Suite-V3.exe` on the Desktop; it does not remove differently named suites, settings, keys, or backups.

Existing V2 clients use the same signed `manifest-v2.json` feed to discover V3. The V2-named asset in this release contains the **identical V3 executable** for old download links and updater compatibility. An in-app upgrade keeps the installed file's name/location. Previous genuine V2 builds remain available in their original releases.

Earlier local V3 test builds also used version 13.0.0. Use the current downloader to replace those with build **01589DA9**; the version-based updater does not regard the same version as newer.

[Join Discord](https://discord.gg/3nrUffpVzt) and open a support ticket for your license key. Socials and COD Config Installer remain key-free. The app remains free, and X3D Core Tester, CoreCycler, and y-cruncher remain excluded.

### Verification and Limits

- Package integrity, authenticated extraction, and private-data/secret checks passed before publication.
- All eight native screens, live sensors, startup/progress visibility, and layout checks passed. Native window sizes included 1920x1080, 1536x864, and 1280x720; browser layout checks also included 1366x768.
- Eight simulated GPU-process cases passed in Windows PowerShell 5.1 and the compiled PowerShell host. Driver-package and companion-inventory fixture tests passed.
- The GPU-script failure was reproduced and corrected. Tests did not perform a real DDU cleanup, driver installation, app removal, or Windows repair. Maintenance results depend on the system and selected operation.

### Download Integrity

- Preferred file: `TaC9-PC-Optimization-Suite-V3.exe`
- Compatibility filename: `TaC9-PC-Optimization-Suite-V2.exe` (identical V3 bytes)
- Size: 200,761,248 bytes (approximately 191.5 MiB)
- SHA-256 for either executable: `41DDD93EE56B56B78C925F40E9A5796AB9429E2F61A9595E99693257D557F652`
- Signed update manifest and internal package integrity; **not Windows Authenticode-signed**. Do not disable Windows security protections.

## 12.2.13 - September 6, 2026

[Download the release](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/tag/v12.2.13).

### Updates on Every Launch

- Removed the four-hour startup update cache. Every normal launch now requests fresh suite and supported tool update information.
- The signed suite release continues to update all eight built-in workspaces as one package. Independent tool checks cover DDU, NVCleanstall, ISLC, and the approved compatible NVIDIA Profile Inspector release.
- Missing, invalid, or unreachable suite metadata no longer prevents the supported tool checks from being attempted.
- Incomplete checks no longer report that everything is current. The suite opens with verified local copies and tries again on the next launch.
- Preserved signed-manifest, checksum, internal-package verification, and the existing update helper's restart and rollback behavior.
- Preserved signed timestamp text when the update functions are tested under newer PowerShell versions.
- Existing workspace layouts, artwork, license behavior, and maintenance action controls are unchanged. X3D Core Tester, CoreCycler, and y-cruncher remain excluded.

### Installing This Update

In 12.2.12, select **Check for Updates** once to bypass that version's four-hour startup cache. Alternatively, close the suite and run the short PowerShell command on the repository home page. The old version remains available as its own release.

Startup checks do not perform driver cleanup, Windows repair, app removal, or COD configuration. Tool updates follow the suite's supported sources and compatibility choices, not arbitrary third-party versions.

### Verification

- Passed 16 startup-update regression cases in Windows PowerShell 5.1 and PowerShell 7, including repeat launches, unavailable sources, missing tool updater, invalid manifests, checksum failures, package rejection, and verified installer handoff.
- The regression harness used the real published manifest and packaged public-key verifier; update downloads and process launches were mocked to avoid changing the test PC.
- Full build, COD regression harness, package verification, extraction verification, and UI startup smoke passed.
- Package-integrity and launcher-portability checks passed, including tampering rejection.

### Download Integrity

- File: `TaC9-PC-Optimization-Suite-V2.exe`
- Size: 170,794,992 bytes (approximately 163 MiB)
- SHA-256: `F5461396258409DD7A87F8DF9DE8F316141CB928F23B5BB20313FBD0BE597D22`
- The internal package and updater manifest are signed; the executable is not Windows Authenticode-signed.

## 12.2.12 - September 6, 2026

[Download the release](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/tag/v12.2.12).

### Included

- Eight workspaces: Optimization Suite, Windows Repair, GPU Studio, COD Config Installer, Debloat Tool, ISLC Setup, PC Health Center, and TaC9 Socials.
- The existing TaC9 blue-and-yellow interface, branded headings, and shared controls.
- Integrated COD configuration inside the full suite.

### Changed

- Removed the X3D Core Tester page, navigation entry, native action routes, worker launch path, and packaged tester payload.
- Excluded CoreCycler, y-cruncher, tester artwork, and tester-specific entry-point executables from the new package.
- Preserved the ordinary hardware-monitoring components used by PC Health Center.
- Renumbered the eight remaining navigation items.
- Added app descriptions and one screenshot for each remaining workspace.
- Configured the separate V2 update channel for this repository without changing the legacy suite channel.
- Updated the suite's Discord link to match the license-ticket instructions.
- Included additional third-party notices and the complete original signed ISLC distribution.

### Verification

- Packaged UI checks passed for all eight pages at 2560x1440, 1920x1080, 1366x768, 1024x768, and 800x600, with no horizontal page overflow or broken active images detected.
- Browser checks reported no page-script errors; the tested 3D emblem was nonblank and animated.
- Package-integrity tests accepted the signed internal manifest and rejected direct extracted launch, UI tampering, and manifest rewriting.
- Launcher portability checks passed with renamed/copied and read-only source files; damaged and rebranded package copies were rejected.
- COD regression checks passed 118 cases during the build.

These checks do not replace real-hardware maintenance testing. No driver cleanup, app uninstall, or Windows repair was performed to capture these screenshots. The screenshot environment uses example hardware and status data.

### Download Integrity

- File: `TaC9-PC-Optimization-Suite-V2.exe`
- Size: 170,959,088 bytes (approximately 163 MiB)
- SHA-256: `DB4C71701F6A6E9B01EAAD631E5B693E913E910BBB30B54822BCBB2090E36568`
- The internal package and updater manifest are signed; the executable is not Windows Authenticode-signed.

Get a license key by [joining the TaC9 Discord](https://discord.gg/3nrUffpVzt) and opening a support ticket. Socials and COD Config Installer remain key-free.
