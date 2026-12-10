#!/usr/bin/env bash
set -euo pipefail

echo "=== Scanmon Toolchain Preflight Check ==="

# 1. Python 3.15 + uv
python3 --version
uv --version

# 2. Blender 5.2.x LTS (pinned per)
BLENDER_VER=$(blender --version | head -n 1)
echo "$BLENDER_VER"
if [[ "$BLENDER_VER" != *"5.2."* ]]; then
  echo "WARNING: Expected Blender 5.2.x LTS; found $BLENDER_VER" >&2
fi

# 3. Godot 4.7.x
if command -v godot >/dev/null 2>&1; then
  godot --version
elif [[ -x /Applications/Godot.app/Contents/MacOS/Godot ]]; then
  /Applications/Godot.app/Contents/MacOS/Godot --version
else
  echo "MISSING: Godot 4.7.2 (install with: brew install --cask godot)" >&2
  exit 1
fi

# 4. Xcode & paired iOS device
xcodebuild -version
xcrun devicectl list devices 2>/dev/null | grep -E "iPhone|available" || true

# 5. Validate frozen schemas are valid JSON
python3 - <<'PY'
import glob, json
for p in sorted(glob.glob("schemas/*.json")):
    with open(p) as f:
        data = json.load(f)
    print(f"OK schema: {p} ($id={data.get('$id')})")
PY

echo "=== Preflight Complete ==="
