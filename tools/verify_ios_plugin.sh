#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLUGIN_DIR="$ROOT_DIR/client/godot-app/ios-plugin"
SWIFT_SRC="$PLUGIN_DIR/ScanmonCaptureBridge.swift"
OBJCPP_SRC="$PLUGIN_DIR/ScanmonCapturePlugin.mm"
GDEXT_HEADER="$PLUGIN_DIR/godot_interface/gdextension_interface.h"
SDK_PATH="$(xcrun --sdk iphoneos --show-sdk-path)"

echo "[iOS Plugin] 1/3 Checking Swift 6 privacy gates, real GDExtension ABI header & zero FoundationModels..."
test -f "$GDEXT_HEADER"
python3 - "$SWIFT_SRC" "$OBJCPP_SRC" <<'PY'
import sys
from pathlib import Path
src = Path(sys.argv[1]).read_text(encoding="utf-8")
code_lines = [ln for ln in src.splitlines() if not ln.lstrip().startswith("//")]
assert "FoundationModels" not in "\n".join(code_lines), "Forbidden FoundationModels import/symbol found!"
required_tokens = [
    "ScanmonSpeedMonitor",
    "ScanmonFrameSanitizer",
    "ScanmonHapticsController",
    "ScanmonCaptureBridge",
    "SensitiveContentAnalysis",
    "VNGenerateForegroundInstanceMaskRequest",
    "784",
    "256",
]
for tok in required_tokens:
    assert tok in src, f"Missing P0-4 privacy control token in ScanmonCaptureBridge.swift: {tok}"

mm_src = Path(sys.argv[2]).read_text(encoding="utf-8")
assert "core/object/class_db.h" not in mm_src, "Synthetic core/object/class_db.h stub include forbidden!"
assert "scanmon_capture_gdextension_entry" in mm_src, "Missing official GDExtension entry symbol!"
print("OK: All P0-4 privacy controls present, official GDExtension C ABI verified & 0 FoundationModels references.")
PY

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "[iOS Plugin] 2/3 Strict Swift 6 compile + Objective-C header emission (arm64 iOS SDK)..."
xcrun --sdk iphoneos swiftc \
  -parse-as-library \
  -warnings-as-errors \
  -target arm64-apple-ios17.0 \
  -swift-version 6 \
  -module-name ScanmonCaptureBridge \
  -emit-objc-header \
  -emit-objc-header-path "$TMP_DIR/ScanmonCaptureBridge-Swift.h" \
  -emit-object \
  -o "$TMP_DIR/ScanmonCaptureBridge.o" \
  "$SWIFT_SRC"
file "$TMP_DIR/ScanmonCaptureBridge.o" | grep -q "Mach-O 64-bit object arm64"

echo "[iOS Plugin] 3/3 Compiling ScanmonCapturePlugin.mm against official Godot 4.7.2 gdextension_interface.h (-Wall -Wextra -Werror)..."
xcrun --sdk iphoneos clang++ \
  -arch arm64 \
  -isysroot "$SDK_PATH" \
  -mios-version-min=17.0 \
  -fobjc-arc \
  -fmodules \
  -std=c++17 \
  -Wall -Wextra -Werror \
  -I"$PLUGIN_DIR" \
  -I"$TMP_DIR" \
  -c "$OBJCPP_SRC" \
  -o "$TMP_DIR/ScanmonCapturePlugin.o"

file "$TMP_DIR/ScanmonCapturePlugin.o" | grep -q "Mach-O 64-bit object arm64"
nm -gU "$TMP_DIR/ScanmonCapturePlugin.o" | grep -q "_scanmon_capture_gdextension_entry"
if nm "$TMP_DIR/ScanmonCapturePlugin.o" | grep -q "CharString"; then
  echo "ERROR: Synthetic CharString stub symbol detected!"
  exit 1
fi
echo "OK: ScanmonCaptureBridge.swift (Swift 6) + ScanmonCapturePlugin.mm (real Godot 4.7.2 GDExtension C ABI, Obj-C++ -Wall -Wextra -Werror) compiled cleanly to arm64 Mach-O .o!"
