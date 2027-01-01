# TaC9 Suite source

Start with the feature you use in the app. For a Windows change, the Optimization guide takes you from the button to the code that reads the current setting, saves its previous value where supported, and applies or restores it. [Optimization controls and scripts](OPTIMIZATION.md)

This snapshot covers **TaC9 Suite 13.0.31.10** and package build ID `a550130d-91bb-45b8-94be-c3563eab1e00`. [GitHub release](https://github.com/Tac-9-Pc-Optimizations/TaC9-PC-Optimization-Suite-V2/releases/tag/v13.0.31.10)

| What you want to inspect | Where to look |
| --- | --- |
| TaC9 Personal Settings, individual tweaks, Windows preferences, Services and advanced registry choices | [Optimization guide](OPTIMIZATION.md) · [Windows card scripts](engines/embedded-windows/) · [Settings data](settings/) |
| Recommended Debloat and Cleanup | [Bundled app list](settings/debloat-app-list.json) · [Debloat action](src/PremiumDebloatAction.ps1) · [Cleanup worker](src/PremiumCleanupWorkspace.ps1) |
| Windows repair and VALORANT checks | [Windows engine](engines/TaC9%20V3%20Windows.ps1) · [Repair result handling](src/PremiumRepairVerdicts.ps1) · [VALORANT checker](src/PremiumValorantChecker.ps1) |
| GPU installation, driver choice, rollback and NVIDIA Profile Inspector | [GPU engine](engines/TaC9%20V3%20GPU.ps1) · [Standalone profile action](src/PremiumGpuStandaloneProfile.ps1) · [617.42 profile](src/nvidia/617.42.txt) |
| Call of Duty config installer and the four bundled game config files | [Installer code](cod/src/) · [Config files](cod/payload/) |
| App Updater, Suite update verification and the replacement helper | [App Updater](engines/TaC9%20V3%20App%20Updater.ps1) · [Gateway](engines/TaC9%20V3%20Gateway.ps1) · [Update helper](engines/TaC9%20V3%20Update%20Helper.ps1) |
| Update approval and file verification | [Startup checks](tests/Test-PremiumStartupUpdates.ps1) · [App Updater checks](tests/Test-AppUpdaterSignedInputs.ps1) · [Vendor files](build-tools/Test-SuiteVendorInputs.ps1) · [WebView2 setup](tests/Test-SuitePrerequisites.ps1) |
| Personal Settings recovery and Search | [Settings backup and Windows restore point](src/PremiumPersonalSettingsV2.ps1) · [Restore point checks](tests/Test-PersonalRestorePoint.ps1) · [Search checks](tests/Test-ReviewedPersonalSearch.ps1) |
| Globe rendering and visibility | [Animation clock](ui/visual-upgrades.js) · [Simulated display timing](tests/Test-GlobeRenderClock.cjs) |
| ISLC setup | [ISLC action](src/PremiumIslcAction.ps1) · [ISLC engine](engines/TaC9%20ISLC%20Premium.ps1) |
| Home, PC Health Center, hardware readings and the desktop interface | [Dashboard](src/PremiumDashboardSnapshot.cs) · [Health collector](src/HealthSnapshotCollector.cs) · [Branding and UI code](ui/) · [Native shell](src/PremiumShell.cs) |
| Social links and wallpaper | [Socials](engines/TaC9%20Socials.ps1) · [Wallpaper](engines/TaC9%20Wallpaper.ps1) |
| Honey-globe startup and desktop emblem | [Blender studio](ui-authoring/honey/blender/build-studio.py) · [Wordmark alignment](ui-authoring/honey/blender/center_wordmark.py) · [Animated honey](ui-authoring/honey/globe-honey.js) · [Startup player](src/honey-video/player.js) · [Classic HD desktop icon generator](src/honey-desktop-emblem/classic-hd/build-ico.cjs) |
| Round 2 coupon lookup and seasonal artwork | [Studio and gift picker](src/christmas-studio/) · [Snow crystal artwork and motion](src/snow/) · [Native gift ticket](src/PremiumChristmasDraw.cs) · [Desktop shortcut icons](src/PremiumDesktopIcons.cs) · [Santa voice generator](build-tools/Render-Christmas-Santa-Invitation.py) · [Caption timing](src/christmas-media/christmas-santa-invitation.json) |
| Build scripts, launcher and test code | [Build tools](build-tools/) · [Launcher templates](launcher/) · [Tests](tests/) |

The in-app source viewer uses an offline catalog of commands for individual actions. To see the example from Windows Repair, search the catalog for `card:17`. [Action source catalog](ui/assets/optimization-source.json) · [Windows Settings live refresh](src/PremiumPreferenceShellRefresh.ps1) · [MW4 network measurements](src/PremiumNicConnection.ps1) · [Gaming Network Diagnostics](src/PremiumNetworkDiagnostics.ps1) · [MW4 port checks and repairs](diagnostics/mw4/TaC9-MW4-NAT.ps1) · [LibreSpeed license and source](third-party/librespeed/NOTICE.txt)

The draw has closed. [My Christmas coupon](ui/assets/christmas-ticket-archive.js) checks for an existing Round 2 ticket on the same PC. The public snapshot includes the [client lookup](src/PremiumChristmasDraw.cs) and its [simulated responses](tests/Test-ChristmasGiftLookup.cs). The inventory identifies any substitutions in exported files and records the original and public file hashes. [Export transformations](redactions.json)

## How the snapshot was prepared

The `src` folder contains editable modules. The `engines` folder shows how those modules are assembled for the app. The Windows worker’s embedded PowerShell scripts and service definitions are expanded into readable files. This makes it possible to search for a registry value or service name directly on GitHub. [Windows scripts](engines/embedded-windows/) · [Service profile](settings/service-profile.json)

The file inventory records source paths, SHA-256 values and export transformations. Private production credentials and signing inputs are represented by placeholders or kept outside the snapshot. Reproducing a production-signed installer requires the maintainer’s signing environment and external dependencies. [File provenance](source-provenance.json) · [Export transformations](redactions.json) · [Visual asset inventory](visual-asset-inventory.json)

Vendor utilities such as NVCleanstall, DDU and ISLC have their own distribution terms. The TaC9 code that calls them is included here. Upstream source and license notices are collected alongside those integrations. [Third-party notices](third-party/) · [Dependency guide](../docs/THIRD-PARTY.md)
