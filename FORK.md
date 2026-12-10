# Fork changes

This fork of [xibbon/GodotApplePlugins](https://github.com/xibbon/GodotApplePlugins) starts from upstream `main` at
`7c2dd33` (release "Addons build for 7c2dd33"). Only the Game Center addon (`GodotApplePluginsGameCenter`) is changed
and built; the other addons are untouched.

Changes are listed per fork version, newest first.

## ck-v1.1.0
Builds on `ck-v1.0.0`.

### iCloud availability

#### Why
Game Center saved games are stored in the iCloud of the device's Apple Account, which can differ from the Game Center
account. A game needs to tell the player when iCloud is off, also when Game Center is not signed in — but without this
the iCloud state is only known from a saved-game call's error, and those calls need a signed-in Game Center player.

#### What changed (`Sources/GodotGameCenter/GameCenter.swift`, `doc_classes/GameCenterManager.xml`)
- **New `is_icloud_available() -> bool`**: whether `FileManager.default.ubiquityIdentityToken` is not nil.
- **New `icloud_identity() -> String`**: SHA-256 (hex) of the archived token, `""` when there is none.
  The mark is per device: the same Apple Account gave different marks on an iPhone and a simulator, so compare it
  only with a value stored on the same device.
- Both answer at once, need no network and no Game Center sign-in, and need the app's iCloud entitlement.

### Only the built platforms in the `.gdextension`

#### Why
`fork/build_game_center.sh` builds the iOS frameworks and the macOS arm64 editor framework only. Upstream's
`.gdextension` also lists macOS x86_64 and the Windows / Linux editor stubs; with a fresh copy of this build those
files are missing, and a copy kept from an upstream release lacks this fork's additions (the sign-in signal of
ck-v1.0.0, `is_icloud_available`) anyway.

#### What changed (`addons/GodotApplePluginsGameCenter/godot_apple_plugins_game_center.gdextension`)
- `[libraries]` and `[dependencies]` list only `ios` and `macos.arm64`. Other editors (Windows, Linux, Intel Mac) do
  not load the addon.

#### To support another editor later
Upstream's release makes the stubs in two steps: `GodotApplePluginsStubGenerator` writes C sources from the Swift
code on a Mac (`make split-generate-stubs`), then each OS compiles them (see `.github/workflows/build-and-release.yml`).
Generate the sources from this fork, compile the `.dll` / `.so` on that OS, and add their lines back.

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
When Apple asks the player to sign in by handing a sign-in view to the game (see "Seen on a device" below for
iOS 26+), `authenticate()` presents it and emits nothing, so the game cannot tell "the sign-in view is open (wait for
the player)" from "Apple has not answered yet". When there is no view controller to present on, the view is silently
dropped and no answer ever comes.

#### What changed (`Sources/GodotGameCenter/GameCenter.swift`, `doc_classes/GameCenterManager.xml`)
- **New signal `authentication_view_presented`** (no arguments): emitted right after Apple's sign-in view is presented.
  `authentication_result` still follows when the player signs in or closes the view.
- **iOS: no view controller to present on** → emits `authentication_error` ("No view controller to present the Game
  Center sign-in view") and `authentication_result(false)` instead of staying silent.

#### Seen on a device
- **iOS 26 and later** (iPhone 12 Pro, iOS 27.2.1, 2026-12-07): the system shows its own sign-in overlay and does not
  hand a view controller to the authenticate handler, so `authentication_view_presented` is never emitted there and
  the game is not told that the overlay is open (no focus, pause or `GKAccessPoint.isPresentingGameCenter` change
  either). `authentication_result` still arrives after the player signs in.
- **iOS 17–18** (the view controller is handed to the game; the path this signal and the fallback were written for):
  not tried on a device yet.
