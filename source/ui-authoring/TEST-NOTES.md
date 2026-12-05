# TaC9 Visual Test 01

This is a separate, visual-only test of the existing TaC9 suite. It preserves the original navigation, layout, wordmarks, controls, and backgrounds.

Visual revision 4 opens borderless across the selected monitor. Its new full-screen Blender-built chassis has machined panels, routed blue/gold conductors, and a larger rotating TaC9 globe. The 4.6-second entrance charges the emblem, retracts the panels, pushes the camera inward, and discharges into the existing suite. The camera and reveal ease into their final positions together, and the final lightning fades before the handoff. The outer emblem lightning is thicker, moves independently, and carries traveling pulses and occasional return strikes. Original emblem artwork remains free of reflective white highlights.

Cold startup keeps the old splash layout out of the first frame. The full-screen canvas starts in its final position and appears only after its scene, textures, camera, and display font are initialized. The native window remains transparent during WebView initialization and the HTML loading/fade stage, then presents the completed scene without showing a separate loading screen. A bounded static-chassis fallback allows startup to continue if 3D initialization fails.

The readability pass covers all eight workspaces and all five PC Health Center tabs. Data labels, tables, descriptions, logs, status text, and units are enlarged. Branded text retains its blue/gold treatment with less color edging and a more even face contrast. Smaller screens wrap or scroll content instead of squeezing the lettering.

## Try The Test

The opening now assembles inward over 2.4 seconds: the four Blender-built silver sections slide in from the corners with a subtle stagger while the emblem and camera settle into place. Channel lighting rises as the parts arrive. This motion begins only after the native window is visible. Startup waits for assembly to finish before allowing the existing 4.6-second outward burst into the suite.

The progress bar, current stage, and percentage remain visible throughout startup, inward assembly, and the splash hold. They disappear together only when the outward transition into the suite starts.

Open `TaC9-Visual-Test.exe`. Keep the EXE, its DLLs, and the UI folder together. Blender and Node.js are not needed to run this packaged preview. The same WebView2 runtime used by the original suite is required.

The full-screen icon switches between full-monitor and windowed mode. The splash includes full-screen and close controls as well. The test does not hide or change Windows taskbar settings.

- Watch the rotating globe, its blue/gold electrical surround, and the splash lightning.
- The Blender-modeled electrical cores and halos also appear on the header, repair/progress, license, and Socials globes. Light travels along the arcs while the globe spins.
- At the end of the splash, a light burst expands outward from the emblem and reveals the suite.
- Visit all eight existing workspaces to compare the visual polish, transitions, and hover trims.
- The replay control in the bottom status bar reopens the new splash in review mode. Use the arrow in its lower-right corner to trigger the burst and continue. The pause control stops/resumes globe rotation.

## Test Boundaries

This EXE does not run optimizations, install drivers, remove apps, check customer releases, access saved licenses, or replace the original suite. Maintenance buttons demonstrate the original UI's browser-preview behavior only. Any displayed readings/results are preview data, not live measurements or verified PC changes. External links are disabled in this visual-only host.

The only native messages accepted by this test EXE are close, minimize, maximize, window dragging, and notification that the splash is ready to show. Browser cache/preferences are isolated under `%LOCALAPPDATA%\TaC9-Visual-Test\Preview-01`, separate from the suite's data.

Nothing in this test is uploaded to GitHub or connected to the released app's updater. The EXE is a local test build, not an Authenticode-signed release. No Windows security setting or virtualization setting is changed.

## Feedback To Check

Emblem electrical surround and afterglow; lightning branching; globe rotation speed; light-burst brightness and size; the reveal speed; readable text; hover trim alignment; and any transition that feels too strong or too slow.
