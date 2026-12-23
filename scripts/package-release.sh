#!/usr/bin/env bash
set -euo pipefail

# Packages GitHub Release artifacts:
#   1. dist/DJMAX-Launcher-<version>.dmg (+ .sha256)
#   2. dist/djmax-mac-engine-<version>.tar.xz (+ .sha256) — sanitized & relocatable
VERSION="${1:-v0.1.0}"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
ENGINE_SRC="${DJMAX_ENGINE_SRC:-$HOME/Library/Application Support/DJMAXMac/Engines/wine-djmax-patched}"
STAGING_ROOT="$(mktemp -d /tmp/djmax-release-XXXXXX)"
trap 'rm -rf "$STAGING_ROOT"' EXIT

echo "==> [1/4] Building Release app bundle via scripts/package-app.sh..."
"$ROOT_DIR/scripts/package-app.sh"

echo "==> [2/4] Creating drag-and-drop DMG (DJMAX-Launcher-${VERSION}.dmg)..."
DMG_STAGE="$STAGING_ROOT/dmg"
mkdir -p "$DMG_STAGE"
cp -R "$DIST_DIR/DJMAX Launcher.app" "$DMG_STAGE/DJMAX Launcher.app"
ln -s /Applications "$DMG_STAGE/Applications"
xattr -cr "$DMG_STAGE/DJMAX Launcher.app" 2>/dev/null || true

DMG_OUT="$DIST_DIR/DJMAX-Launcher-${VERSION}.dmg"
rm -f "$DMG_OUT" "$DMG_OUT.sha256"
hdiutil create \
  -volname "DJMAX Mac Launcher" \
  -srcfolder "$DMG_STAGE" \
  -ov -format UDZO -imagekey zlib-level=9 \
  "$DMG_OUT" >/dev/null
(cd "$DIST_DIR" && shasum -a 256 "$(basename "$DMG_OUT")" > "$(basename "$DMG_OUT").sha256")
echo "    Created: $DMG_OUT ($(du -h "$DMG_OUT" | awk '{print $1}'))"

echo "==> [3/4] Sanitizing & archiving prebuilt engine (djmax-mac-engine-${VERSION}.tar.xz)..."
if [ ! -x "$ENGINE_SRC/bin/wine" ]; then
  echo "ERROR: Patched engine not found at $ENGINE_SRC" >&2
  exit 1
fi

ENGINE_STAGE="$STAGING_ROOT/engine/wine-djmax-patched"
mkdir -p "$STAGING_ROOT/engine"
cp -a "$ENGINE_SRC" "$ENGINE_STAGE"

# Strip any machine-specific LC_ID_DYLIB paths (e.g. /Users/<name>/...) so archive is 100% relocatable & PII-free
python3 - "$ENGINE_STAGE" <<'PY'
import glob, os, subprocess, sys
root = sys.argv[1]
targets = (
    glob.glob(os.path.join(root, "lib", "wine", "x86_64-unix", "*.so"))
    + glob.glob(os.path.join(root, "lib", "*.dylib"))
)
fixed = 0
for p in targets:
    if os.path.islink(p) or not os.path.isfile(p):
        continue
    out = subprocess.run(["otool", "-D", p], capture_output=True, text=True).stdout.splitlines()
    ids = [ln.strip() for ln in out if ln.strip() and not ln.strip().endswith(":")]
    if any(i.startswith("/Users/") or i.startswith("/opt/homebrew/") or i.startswith("/tmp/") for i in ids):
        new_id = f"@rpath/{os.path.basename(p)}"
        os.chmod(p, os.stat(p).st_mode | 0o200)
        subprocess.run(["install_name_tool", "-id", new_id, p], check=True)
        subprocess.run(["codesign", "--force", "--sign", "-", p], stderr=subprocess.DEVNULL)
        fixed += 1

# Verify zero /Users/ or /opt/homebrew/ absolute Mach-O references remain
bad = []
all_bins = (
    glob.glob(os.path.join(root, "bin", "*"))
    + glob.glob(os.path.join(root, "lib", "wine", "x86_64-unix", "*.so"))
    + glob.glob(os.path.join(root, "lib", "*.dylib"))
)
for p in all_bins:
    if os.path.islink(p) or not os.path.isfile(p):
        continue
    out = subprocess.run(["otool", "-L", p], capture_output=True, text=True).stdout
    if "is not an object file" in out or not out:
        continue
    for line in out.splitlines():
        s = line.strip()
        if not s or s.endswith(":"):
            continue
        dep = s.split(" ")[0]
        if dep.startswith("/Users/") or dep.startswith("/opt/homebrew/") or dep.startswith("/tmp/"):
            bad.append((os.path.relpath(p, root), dep))
print(f"    Sanitized {fixed} Mach-O install_names; remaining absolute refs: {len(bad)}")
if bad:
    for item in bad[:20]:
        print("    BAD:", item)
    sys.exit(1)
PY

xattr -cr "$ENGINE_STAGE" 2>/dev/null || true

# Smoke-test the sanitized copy before compressing
"$ENGINE_STAGE/bin/wine" --version >/dev/null

ENGINE_OUT="$DIST_DIR/djmax-mac-engine-${VERSION}.tar.xz"
rm -f "$ENGINE_OUT" "$ENGINE_OUT.sha256"
if command -v xz >/dev/null 2>&1; then
  COPYFILE_DISABLE=1 tar -cf - -C "$STAGING_ROOT/engine" wine-djmax-patched | xz -6 -T0 > "$ENGINE_OUT"
else
  COPYFILE_DISABLE=1 tar -cJf "$ENGINE_OUT" -C "$STAGING_ROOT/engine" wine-djmax-patched
fi
(cd "$DIST_DIR" && shasum -a 256 "$(basename "$ENGINE_OUT")" > "$(basename "$ENGINE_OUT").sha256")
echo "    Created: $ENGINE_OUT ($(du -h "$ENGINE_OUT" | awk '{print $1}'))"

echo "==> [4/4] Release artifacts ready in $DIST_DIR:"
ls -lh "$DMG_OUT" "$DMG_OUT.sha256" "$ENGINE_OUT" "$ENGINE_OUT.sha256"
