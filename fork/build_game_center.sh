#!/usr/bin/env bash
# Fork: builds ONLY the Game Center addon (+ the SwiftGodot runtime it needs) in one step.
#
# Usage (from anywhere):   ./fork/build_game_center.sh
# Result:                  fork/out/addons/GodotApplePluginsGameCenter/
#                          fork/out/addons/GodotApplePluginsRuntime/
#
# Same steps as upstream's release (Makefile: build, dist, split-dist), limited to:
#   - iOS device (arm64), iOS Simulator (arm64 + x86_64), macOS arm64 (the Godot editor on Apple silicon);
#   - Release configuration, no code signing (Xcode signs the whole game when it is exported).
# Not built here: macOS x86_64 (Intel Mac editors) and the Windows / Linux editor stubs; since ck-v1.1.0 the addon's
# .gdextension lists only what this script builds (ios, macos.arm64). See FORK.md.
# Why a script instead of `make`: upstream's Makefile uses unquoted paths and breaks when the clone path contains
# spaces. This script quotes every path and only calls upstream's own helper scripts.
# Needs: Xcode (xcodebuild), Python 3, and the SwiftGodot macro trusted once in Xcode ("Trust & Enable").

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FRAMEWORK="GodotApplePluginsGameCenter"
RUNTIME="SwiftGodotRuntime"
CONFIG="Release"
DERIVED="$ROOT/.xcodebuild"            # + "", "simulator", "arm64" (same folders as upstream's Makefile)
OUT="$ROOT/fork/out/addons"
SYMBOLS=(python3 "$ROOT/scripts/framework_symbols.py")
RUNTIME_RPATH="@loader_path/../../../../../GodotApplePluginsRuntime/bin"
RUNTIME_FRAMEWORK_RPATH="@loader_path/../../../GodotApplePluginsRuntime/bin"
RUNTIME_LOAD_DYLIB="@rpath/$RUNTIME.framework/Versions/A/$RUNTIME"

step() { printf '\n==> %s\n' "$*"; }
fail() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }

cd "$ROOT"
command -v xcodebuild >/dev/null || fail "xcodebuild not found (install Xcode)."

step "Resolving Swift packages (SwiftGodot)"
swift package resolve

# --- 1. Build -------------------------------------------------------------------------------------------------------
# build <destination> <derived data suffix> <products folder> <relink platform or "">
build() {
	local destination="$1" suffix="$2" products="$3" relink="$4"
	step "Building $FRAMEWORK for $destination"
	xcodebuild \
		-workspace ".swiftpm/xcode/package.xcworkspace" \
		-scheme "$FRAMEWORK" \
		-configuration "$CONFIG" \
		-destination "$destination" \
		-derivedDataPath "$DERIVED$suffix" \
		GCC_GENERATE_DEBUGGING_SYMBOLS=YES DEBUG_INFORMATION_FORMAT=dwarf-with-dsym \
		CODE_SIGNING_ALLOWED=NO OTHER_LDFLAGS="-Xlinker -headerpad_max_install_names" \
		-quiet build
	if [ -n "$relink" ]; then
		"$ROOT/relink_without_swiftsyntax.sh" --derived-data "$DERIVED$suffix" --config "$CONFIG" \
			--framework "$FRAMEWORK" --platform "$relink" --arch arm64
	fi
	"${SYMBOLS[@]}" generate "$DERIVED$suffix/Build/Products/$products/PackageFrameworks/$FRAMEWORK.framework"
}

build "generic/platform=iOS" "" "$CONFIG-iphoneos" ios
build "generic/platform=iOS Simulator" "simulator" "$CONFIG-iphonesimulator" ""
build "platform=macOS,arch=arm64" "arm64" "$CONFIG" macos

DEVICE="$DERIVED/Build/Products/$CONFIG-iphoneos/PackageFrameworks"
SIMULATOR="${DERIVED}simulator/Build/Products/$CONFIG-iphonesimulator/PackageFrameworks"
MACOS="${DERIVED}arm64/Build/Products/$CONFIG/PackageFrameworks"

# --- 2. Package (like the release zip) ------------------------------------------------------------------------------
step "Packaging into fork/out/addons"
rm -rf "$ROOT/fork/out"
GC="$OUT/$FRAMEWORK"
RT="$OUT/GodotApplePluginsRuntime"
mkdir -p "$GC/bin" "$RT/bin"

# Game Center: iOS device + simulator in one xcframework, the macOS framework for the editor, its class docs.
"${SYMBOLS[@]}" xcframework "$GC/bin/$FRAMEWORK.xcframework" "$DEVICE/$FRAMEWORK.framework" \
	"$SIMULATOR/$FRAMEWORK.framework" --xcodebuild xcodebuild
rsync -a "$MACOS/$FRAMEWORK.framework/" "$GC/bin/$FRAMEWORK.framework"
"${SYMBOLS[@]}" copy "$MACOS/$FRAMEWORK.framework" "$GC/bin/$FRAMEWORK.framework.dSYM"
DOCS="$GC/bin/$FRAMEWORK.framework/Resources/doc_classes"
rm -rf "$DOCS"
mkdir -p "$DOCS"
sed -n 's/^[[:space:]]*\([A-Za-z_][A-Za-z0-9_]*\)\.self,.*/\1/p' "$ROOT/Sources/GodotGameCenter/GodotGameCenter.swift" |
	while read -r class_name; do
		if [ -f "$ROOT/doc_classes/$class_name.xml" ]; then
			cp "$ROOT/doc_classes/$class_name.xml" "$DOCS/"
		fi
	done
cp "$ROOT/addons/$FRAMEWORK/godot_apple_plugins_game_center.gdextension" "$GC/"
cp "$ROOT/LICENSE" "$GC/LICENSE"

# Runtime: the SwiftGodot runtime the Game Center addon loads (prebuilt by SwiftGodot, repackaged like upstream).
"${SYMBOLS[@]}" xcframework "$RT/bin/$RUNTIME.xcframework" "$DEVICE/$RUNTIME.framework" "$SIMULATOR/$RUNTIME.framework" \
	--xcodebuild xcodebuild --allow-missing-symbols \
	--search-root "$DERIVED" --search-root "${DERIVED}simulator" --search-root "$ROOT/.build/artifacts"
rsync -a "$MACOS/$RUNTIME.framework/" "$RT/bin/$RUNTIME.framework"
"${SYMBOLS[@]}" copy "$MACOS/$RUNTIME.framework" "$RT/bin/$RUNTIME.framework.dSYM" --allow-missing-symbols \
	--search-root "${DERIVED}arm64" --search-root "$ROOT/.build/artifacts"
cp "$ROOT/addons/GodotApplePluginsRuntime/README.md" "$RT/"
cp "$ROOT/LICENSE" "$RT/LICENSE"

# --- 3. macOS: point the Game Center framework at the runtime folder (upstream split-dist set_runtime_rpath) ----------
step "Fixing the macOS runtime path"
BINARY="$GC/bin/$FRAMEWORK.framework/Versions/A/$FRAMEWORK"
has_rpath() { otool -l "$1" | grep -Fq "path $2 "; }
if ! has_rpath "$BINARY" "$RUNTIME_RPATH"; then
	if has_rpath "$BINARY" "$MACOS"; then
		install_name_tool -rpath "$MACOS" "$RUNTIME_RPATH" "$BINARY"
	else
		install_name_tool -add_rpath "$RUNTIME_RPATH" "$BINARY"
	fi
fi
has_rpath "$BINARY" "$RUNTIME_FRAMEWORK_RPATH" || install_name_tool -add_rpath "$RUNTIME_FRAMEWORK_RPATH" "$BINARY"
if has_rpath "$BINARY" "$MACOS"; then
	install_name_tool -delete_rpath "$MACOS" "$BINARY"
fi
otool -L "$BINARY" | grep -Fq "$RUNTIME_LOAD_DYLIB" || fail "the macOS framework does not load $RUNTIME_LOAD_DYLIB"
[ -f "$RT/bin/$RUNTIME.framework/Versions/A/$RUNTIME" ] || fail "the macOS runtime is missing"

# --- 4. Summary -----------------------------------------------------------------------------------------------------
step "Done: fork/out/addons"
binaries=(
	"$GC/bin/$FRAMEWORK.xcframework"/ios-*/"$FRAMEWORK.framework/$FRAMEWORK"
	"$BINARY"
	"$RT/bin/$RUNTIME.xcframework"/ios-*/"$RUNTIME.framework/$RUNTIME"
	"$RT/bin/$RUNTIME.framework/Versions/A/$RUNTIME"
)
[ "${#binaries[@]}" -eq 6 ] || fail "expected 6 binaries (2 iOS slices x 2 + 2 macOS), found ${#binaries[@]}"
for binary in "${binaries[@]}"; do
	[ -f "$binary" ] || fail "missing: ${binary#"$ROOT/"}"
	printf '  %-95s %s\n' "${binary#"$OUT/"}" "$(lipo -archs "$binary")"
done
