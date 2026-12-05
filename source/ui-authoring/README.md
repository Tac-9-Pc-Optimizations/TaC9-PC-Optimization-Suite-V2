# TaC9 Visual Test 01

A separate visual-only copy of the existing suite, not a redesigned layout or a production release. All eight original workspaces, backgrounds, wordmarks, and controls are retained.

## Scope And Safety

- The original TaC9 artwork remains on the globe's curved front and back faces, with physically shaded surfaces and refined reflections.
- Blender supplies the model, six tapered electrical arcs with core/halo/aura layers, and a reference rotation timeline. Three.js renders the exported geometry and animates its rotation and light at runtime.
- Splash revision 2 uses eight actual Blender Cycles lightning plates plus a rendered emblem discharge, with Blender's Fog Glow compositor. Canvas composites these assets with timed attack/return/decay. The earlier edge-strike composition is restored; the rejected thin radial rays and painted circular wave are removed. The reveal is feathered. It is not a prerecorded movie.
- The electrical surround is shared by the splash, header, repair, operation, license, and Socials globes. Windows reduced motion does not freeze the globe; secondary layout motion is suppressed.
- Revision 3 adds nine camera-facing outer-corona meshes, keeping lightning visible around the silhouette at every globe angle. The original 18 face-arc meshes remain. Reflective white glare is removed with matte artwork materials. Brighter Blender plates, occasional double strikes, and three waves extend the transition to approximately 4.8 seconds.
- The splash ends with an emblem-centered charge and expanding light front that reveals the original suite. Replay and pause controls are in the bottom status bar.
- Hover trims follow actual control borders and pause when idle. Active operation trims retain their verification-state exception. Hover shading and page/dialog transitions do not change layout geometry.
- All system readings and maintenance sessions are examples. Buttons demonstrate interface states only; they do not invoke native commands, download drivers, change settings, or access licenses.
- Nothing here publishes to GitHub or modifies the production suite, release version, or updater.
- The original UI, native project, and desktop EXE were copied and hash-verified before work. `artifacts/snapshot.json` records the separate backup and working paths; the backup contains `verified-manifest.json`.

## Windows Test

Open `../../outputs/TaC9-Visual-Test-01/TaC9-Visual-Test.exe`, keeping its DLLs and UI folder together. Blender and Node.js are not needed for the package. WebView2 is required, as in the original suite. See `TEST-NOTES.md` for feedback controls.

This host only accepts close, minimize, maximize, and window-drag messages. External links are disabled. Its cache is isolated under `%LOCALAPPDATA%\TaC9-Visual-Test\Preview-01`. No original EXE, saved license, updater, virtualization setting, or security setting is changed.

## Local Preview

Run from this directory with Node.js:

```powershell
node server.mjs 8893
```

Open http://127.0.0.1:8893/. Add `?splash=review` to hold the splash until the continue-arrow is pressed. The server binds only to localhost, serves local assets, and provides no write or command endpoints. Source and globe changes refresh the browser automatically. The packaged EXE does not depend on this server.

## Blender

The portable Blender executable is at `../../tools/blender-portable/blender-5.2.0-windows-x64/blender.exe`.

```powershell
& ../../tools/blender-portable/blender-5.2.0-windows-x64/blender.exe --background --factory-startup --python blender/build_assets.py -- --globe-only
```

- `blender/splash-poster.blend`: the TaC9 globe, electrical surrounds, scene lighting, and reference rotation timeline (frames 1-240 at 24 fps).
- `blender/gpu-studio.blend`: the shelved illustrative GPU concept. It is not used in the restored original UI.
- `blender/live_preview.py`: watches `live-preview.json` to refresh the visible Blender scene. Unsaved changes are backed up to `blender/live-backups` before refresh.
- `assets/tac9-globe.glb`: the exported model and electrical meshes used throughout the preview.
- `blender/build_splash_lightning.py`: creates the splash-only lightning plates, editable `splash-lightning.blend` and `emblem-discharge.blend` scenes, and `assets/splash-lightning/manifest.json`.

Blender's timeline Play control plays its reference globe rotation. The browser animates the exported model at the original suite's per-emblem speeds. The build also produces a 96-sample Cycles reference image, `assets/splash-poster.png`.

## Verification

Build the isolated Windows package with `native/build-test.ps1`. Do not use the copied production project's build script for this test.

`tests/visual-upgrades.cjs` uses Playwright, Brave, and Sharp. It checks actual globe pixels/movement, independently animated electrical light, pause/resume, all ten post-splash globe instances, original geometry across all eight workspaces, hover traces, burst origin/cleanup, and 1920x1080, 1366x768, 800x600, and 390x844 viewports. Results and screenshots are in `artifacts`.

The EXE accepts `--smoke <absolute-artifacts-directory>` to check the actual Windows WebView2 renderer and capture splash, burst, and suite frames. It verifies rotation, all 27 electrical mesh layers, the nine rendered lightning plates, completed reveal, and disconnected maintenance actions.

The old `app.js`, `style.css`, and `tests/preview.cjs` belong to the shelved layout experiment and are not used by this preview.

The package includes WebView2, Three.js, Lucide, and font notices. Original TaC9 artwork and approved surface trim helpers were copied without changing their production versions.
