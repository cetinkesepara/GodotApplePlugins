# Fork changes

This fork of [xibbon/GodotApplePlugins](https://github.com/xibbon/GodotApplePlugins) starts from upstream `main` at
`7c2dd33` (release "Addons build for 7c2dd33"). Only the Game Center addon (`GodotApplePluginsGameCenter`) is changed
and built; the other addons are untouched.

Changes are listed per fork version, newest first.

## ck-v1.0.0
Builds on upstream `7c2dd33`.

### One-step build of the Game Center addon

#### Why
Upstream's `Makefile` uses unquoted paths, so `make` fails when the clone's path contains spaces. It also builds every
addon, and its release packaging runs on the author's own machine (signing and notarizing included). This fork keeps
only source in git (no binaries), so anyone using it needs a simple way to build.

#### What changed
- **New `fork/build_game_center.sh`**: builds `GodotApplePluginsGameCenter` and packages it with the SwiftGodot
  runtime, the same way upstream's release does (Release configuration, upstream's `relink_without_swiftsyntax.sh` and
  `scripts/framework_symbols.py`, the same macOS runtime paths). Every path is quoted.
- Built for the iOS device (arm64), the iOS Simulator (arm64 + x86_64) and macOS arm64 (the Godot editor on Apple
  silicon). Not built: macOS x86_64 and the Windows / Linux editor stubs.
- Nothing is signed: Xcode signs the whole game, the plugin included, when the game is exported.
- The output goes to `fork/out/addons/`, which is never committed (`fork/.gitignore`).

#### How to build
1. Open the clone in Xcode once (File > Open the folder), build the `GodotApplePluginsGameCenter` scheme for
   "Any iOS Device" (⌘B) and press **Trust & Enable** when Xcode asks about the `SwiftGodotMacroLibrary` macro.
   Xcode asks again only when the SwiftGodot version changes.
2. From the clone's folder run:
   ```bash
   ./fork/build_game_center.sh
   ```
3. Copy `fork/out/addons/GodotApplePluginsGameCenter/` and `fork/out/addons/GodotApplePluginsRuntime/` into your
   project's `addons/` folder (with the Godot editor closed).

### Sign-in view signal and fallback

#### Why
When Apple asks the player to sign in, `authenticate()` presents Apple's sign-in view and emits nothing, so the game
cannot tell "the sign-in view is open (wait for the player)" from "Apple has not answered yet". When there is no view
controller to present on, the view is silently dropped and no answer ever comes.

#### What changed (`Sources/GodotGameCenter/GameCenter.swift`, `doc_classes/GameCenterManager.xml`)
- **New signal `authentication_view_presented`** (no arguments): emitted right after Apple's sign-in view is presented.
  `authentication_result` still follows when the player signs in or closes the view.
- **iOS: no view controller to present on** → emits `authentication_error` ("No view controller to present the Game
  Center sign-in view") and `authentication_result(false)` instead of staying silent.
