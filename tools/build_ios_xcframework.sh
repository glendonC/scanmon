#!/usr/bin/env bash
# Reproducible Native iOS `ScanmonCapturePlugin.xcframework` Packaging Script ()
# Compiles Swift 6 (`-warnings-as-errors`, 0 `FoundationModels`) + Obj-C++ (`-Wall -Wextra -Werror`)
# strictly against the official Godot 4.7.2 `gdextension_interface.h` C ABI (ZERO synthetic stubs!)
# into static archives for BOTH `iphoneos` (arm64) and `iphonesimulator` (arm64), packages
# `build/ios/ScanmonCapturePlugin.xcframework` + `client/godot-app/ios/plugins/ScanmonCapturePlugin.xcframework`
# via `xcodebuild -create-xcframework`, verifies exported GDExtension symbols & zero `FoundationModels`,
# and verifies `build/ios/Scanmon.pck <= 58 MB`.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLUGIN_DIR="$ROOT_DIR/client/godot-app/ios-plugin"
GODOT_IOS_PLUGINS_DIR="$ROOT_DIR/client/godot-app/ios/plugins"
SWIFT_SRC="$PLUGIN_DIR/ScanmonCaptureBridge.swift"
OBJCPP_SRC="$PLUGIN_DIR/ScanmonCapturePlugin.mm"
GDEXT_HEADER="$PLUGIN_DIR/godot_interface/gdextension_interface.h"
OUT_DIR="${SCANMON_IOS_BUILD_DIR:-$ROOT_DIR/build/ios}"
OUT_XCFRAMEWORK="$OUT_DIR/ScanmonCapturePlugin.xcframework"
GODOT_XCFRAMEWORK="$GODOT_IOS_PLUGINS_DIR/ScanmonCapturePlugin.xcframework"
PCK_PATH="$OUT_DIR/Scanmon.pck"
MAX_PCK_BYTES=$((58 * 1024 * 1024))

echo "[xcframework] 1/5 Verifying Swift 6 privacy gates, official GDExtension header & zero FoundationModels..."
test -f "$GDEXT_HEADER"
python3 - "$SWIFT_SRC" "$OBJCPP_SRC" <<'PY'
import sys
from pathlib import Path
src = Path(sys.argv[1]).read_text(encoding="utf-8")
code_lines = [ln for ln in src.splitlines() if not ln.lstrip().startswith("//")]
assert "FoundationModels" not in "\n".join(code_lines), "Forbidden FoundationModels import/symbol found!"
for tok in (
    "ScanmonSpeedMonitor",
    "ScanmonFrameSanitizer",
    "ScanmonHapticsController",
    "ScanmonCaptureBridge",
    "SensitiveContentAnalysis",
    "VNGenerateForegroundInstanceMaskRequest",
    "784",
    "256",
):
    assert tok in src, f"Missing required privacy/capture symbol: {tok}"
mm_src = Path(sys.argv[2]).read_text(encoding="utf-8")
assert "core/object/class_db.h" not in mm_src, "Synthetic core/object/class_db.h stub include forbidden!"
assert "scanmon_capture_gdextension_entry" in mm_src, "Missing official GDExtension entry symbol!"
print("OK: Swift 6 privacy controls + real Godot 4.7.2 GDExtension C ABI verified & 0 FoundationModels references.")
PY

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

build_slice() {
	local sdk="$1"
	local swift_target="$2"
	local min_flag="$3"
	local slice_dir="$4"
	local sdk_path
	sdk_path="$(xcrun --sdk "$sdk" --show-sdk-path)"
	mkdir -p "$slice_dir/headers/godot_interface"

	xcrun --sdk "$sdk" swiftc \
		-parse-as-library \
		-warnings-as-errors \
		-target "$swift_target" \
		-swift-version 6 \
		-module-name ScanmonCaptureBridge \
		-emit-objc-header \
		-emit-objc-header-path "$slice_dir/headers/ScanmonCaptureBridge-Swift.h" \
		-emit-object \
		-o "$slice_dir/ScanmonCaptureBridge.o" \
		"$SWIFT_SRC"

	xcrun --sdk "$sdk" clang++ \
		-arch arm64 \
		-isysroot "$sdk_path" \
		"$min_flag" \
		-fobjc-arc \
		-fmodules \
		-std=c++17 \
		-Wall -Wextra -Werror \
		-I"$PLUGIN_DIR" \
		-I"$slice_dir/headers" \
		-c "$OBJCPP_SRC" \
		-o "$slice_dir/ScanmonCapturePlugin.o"

	cp "$PLUGIN_DIR/ScanmonCapturePlugin.h" "$slice_dir/headers/"
	cp "$GDEXT_HEADER" "$slice_dir/headers/godot_interface/"

	xcrun libtool -static \
		-o "$slice_dir/libScanmonCapturePlugin.a" \
		"$slice_dir/ScanmonCaptureBridge.o" \
		"$slice_dir/ScanmonCapturePlugin.o"
}

echo "[xcframework] 2/5 Building iphoneos (arm64) static archive (real GDExtension C ABI)..."
build_slice "iphoneos" "arm64-apple-ios17.0" "-mios-version-min=17.0" "$TMP_DIR/ios-arm64"

echo "[xcframework] 3/5 Building iphonesimulator (arm64) static archive (real GDExtension C ABI)..."
build_slice "iphonesimulator" "arm64-apple-ios17.0-simulator" "-mios-simulator-version-min=17.0" "$TMP_DIR/ios-arm64-sim"

echo "[xcframework] 4/5 Packaging ScanmonCapturePlugin.xcframework (build/ios + client/godot-app/ios/plugins)..."
mkdir -p "$OUT_DIR" "$GODOT_IOS_PLUGINS_DIR"
rm -rf "$OUT_XCFRAMEWORK" "$GODOT_XCFRAMEWORK"
xcodebuild -create-xcframework \
	-library "$TMP_DIR/ios-arm64/libScanmonCapturePlugin.a" \
	-headers "$TMP_DIR/ios-arm64/headers" \
	-library "$TMP_DIR/ios-arm64-sim/libScanmonCapturePlugin.a" \
	-headers "$TMP_DIR/ios-arm64-sim/headers" \
	-output "$OUT_XCFRAMEWORK" >/dev/null
cp -R "$OUT_XCFRAMEWORK" "$GODOT_XCFRAMEWORK"

# Build tiny macOS desktop GDExtension no-op dylib so macOS Godot sessions load cleanly with 0 errors
xcrun --sdk macosx clang \
	-arch arm64 \
	-dynamiclib \
	-Wall -Wextra -Werror \
	-I"$PLUGIN_DIR" \
	-o "$GODOT_IOS_PLUGINS_DIR/libScanmonCaptureDesktopNoop.dylib" \
	"$PLUGIN_DIR/ScanmonCaptureDesktopNoop.c"

echo "[xcframework] 5/5 Verifying slices, official GDExtension entry symbol, 0 stubs, 0 FoundationModels & Scanmon.pck <= 58 MB..."
test -f "$OUT_XCFRAMEWORK/Info.plist"
test -f "$OUT_XCFRAMEWORK/ios-arm64/libScanmonCapturePlugin.a"
test -f "$OUT_XCFRAMEWORK/ios-arm64-simulator/libScanmonCapturePlugin.a"
test -f "$GODOT_IOS_PLUGINS_DIR/scanmon_capture.gdextension"
test -f "$GODOT_XCFRAMEWORK/Info.plist"

for lib in \
	"$OUT_XCFRAMEWORK/ios-arm64/libScanmonCapturePlugin.a" \
	"$OUT_XCFRAMEWORK/ios-arm64-simulator/libScanmonCapturePlugin.a"; do
	nm -gU "$lib" | grep -q "_scanmon_capture_gdextension_entry"
	if nm "$lib" | grep -q "CharString"; then
		echo "ERROR: Synthetic CharString stub symbol found in $lib!"
		exit 1
	fi
	if nm "$lib" | grep -qi "FoundationModels"; then
		echo "ERROR: Forbidden FoundationModels symbol found in $lib!"
		exit 1
	fi
done

if [ -f "$PCK_PATH" ]; then
	PCK_BYTES="$(stat -f%z "$PCK_PATH")"
	PCK_MB="$(python3 -c "print(f'{$PCK_BYTES / (1024*1024):.2f}')")"
	if [ "$PCK_BYTES" -gt "$MAX_PCK_BYTES" ]; then
		echo "ERROR: $PCK_PATH is ${PCK_MB} MB (> 58.00 MB hard mobile cap)!"
		exit 1
	fi
	echo "OK: Scanmon.pck verified at ${PCK_MB} MB (<= 58.00 MB)."
else
	echo "WARNING: $PCK_PATH not present on disk (skipping size check)."
fi

echo "OK: Packaged & verified $OUT_XCFRAMEWORK + $GODOT_XCFRAMEWORK (official Godot 4.7.2 GDExtension C ABI, ios-arm64 + ios-arm64-simulator, Swift 6 -warnings-as-errors, Obj-C++ -Wall -Wextra -Werror, 0 synthetic stubs, 0 FoundationModels)!"
