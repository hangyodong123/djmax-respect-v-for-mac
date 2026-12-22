#!/usr/bin/env bash
set -euo pipefail

# DJMAX-Mac Custom Low-Latency Wine Engine Builder (LGPL-2.1 / MIT)
# Builds CrossOver 26.3.0 open-source Wine with:
#   1. 01-winecoreaudio-lowlatency-period.patch (32~128 sample CoreAudio buffer floor)
#   2. 02-kernelbase-steam-inproc-gpu.patch (DXMT Steam CEF in-process Metal UI fix)
#   3. 03-mfplat-dxmt-bga-video.patch (Unity 6 VideoToolbox BGA video fix on DXMT)
#   4. 04-winemac-raw-key-fastpath.patch (Cocoa key/flags direct dispatch + IME cache)
#   5. DXMT builtin overlay (+x winemetal.so)
#   6. GStreamer + Apple VideoToolbox hardware BGA decoding
#   7. MacCoreASIO native Wine builtin ASIO 2.3 COM driver (3.58ms output latency)

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
ENGINES_DIR="${DJMAX_ENGINES_DIR:-$HOME/Library/Application Support/DJMAXMac/Engines}"
BASELINE_WINE="$ENGINES_DIR/wine-baseline/Wine Staging.app/Contents/Resources/wine"
DXMT_ROOT="$ENGINES_DIR/dxmt-baseline"
INSTALL_DIR="$ENGINES_DIR/wine-djmax-patched"
WORK_DIR="${DJMAX_BUILD_WORK_DIR:-/tmp/djmax-crossover-build}"
CX_TARBALL_URL="https://media.codeweavers.com/pub/crossover/source/crossover-sources-26.3.0.tar.gz"
NCPU="$(sysctl -n hw.ncpu)"

if [ ! -d "$BASELINE_WINE/lib" ] || [ ! -d "$DXMT_ROOT" ]; then
  echo "Baseline runtime libs or DXMT not found. Running ./scripts/install-engine.sh first..."
  "$SCRIPT_DIR/install-engine.sh"
fi

echo "==> [1/7] Checking Homebrew build dependencies..."
for formula in mingw-w64 bison gnutls sdl2 vulkan-headers; do
  if ! brew list --formula "$formula" >/dev/null 2>&1; then
    echo "Installing Homebrew dependency: $formula"
    HOMEBREW_NO_AUTO_UPDATE=1 brew install "$formula"
  fi
done

mkdir -p "$WORK_DIR" "$INSTALL_DIR"
ln -sfn "$BASELINE_WINE/lib" "$WORK_DIR/shared-lib"
ln -sfn "$INSTALL_DIR" "$WORK_DIR/install-prefix"

TARBALL="$WORK_DIR/crossover-sources-26.3.0.tar.gz"
echo "==> [2/7] Fetching open-source CrossOver 26.3.0 sources (LGPL-2.1, ~142 MB)..."
if [ ! -s "$TARBALL" ]; then
  curl -L --fail --progress-bar -o "$TARBALL.part" "$CX_TARBALL_URL"
  mv "$TARBALL.part" "$TARBALL"
fi

echo "==> [3/7] Extracting Wine & FreeType headers and applying DJMAX-Mac patches..."
rm -rf "$WORK_DIR/sources" "$WORK_DIR/obj-wine"
tar -xzf "$TARBALL" -C "$WORK_DIR" sources/wine sources/freetype/include

cd "$WORK_DIR/sources/wine"
for p in \
  "$REPO_ROOT/scripts/patches/01-winecoreaudio-lowlatency-period.patch" \
  "$REPO_ROOT/scripts/patches/02-kernelbase-steam-inproc-gpu.patch" \
  "$REPO_ROOT/scripts/patches/03-mfplat-dxmt-bga-video.patch" \
  "$REPO_ROOT/scripts/patches/04-winemac-raw-key-fastpath.patch"; do
  echo "    Applying $(basename "$p")..."
  patch -p1 < "$p"
done

echo "==> [4/7] Configuring & compiling Wine ($NCPU cores)..."
mkdir -p "$WORK_DIR/obj-wine"
cd "$WORK_DIR/obj-wine"

export PATH="/opt/homebrew/opt/bison/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
export CC="clang -arch x86_64"
export CXX="clang++ -arch x86_64"
export OBJC="clang -arch x86_64"
export PKG_CONFIG=false
export CPPFLAGS="-I/opt/homebrew/include"
export CFLAGS="-O2 -Wno-implicit-function-declaration -Wno-deprecated-declarations -Wno-incompatible-function-pointer-types"
export OBJCFLAGS="-O2 -Wno-deprecated-declarations"
export LDFLAGS="-L$WORK_DIR/shared-lib -Wl,-rpath,@loader_path/../.. -Wl,-rpath,@loader_path/.. -Wl,-rpath,@loader_path/../lib"
export FREETYPE_CFLAGS="-I$WORK_DIR/sources/freetype/include"
export FREETYPE_LIBS="-L$WORK_DIR/shared-lib -lfreetype"
export GNUTLS_CFLAGS="-I/opt/homebrew/include"
export GNUTLS_LIBS="-L$WORK_DIR/shared-lib -lgnutls"
export SDL2_CFLAGS="-I/opt/homebrew/include -I/opt/homebrew/include/SDL2"
export SDL2_LIBS="-L$WORK_DIR/shared-lib -lSDL2"
export ac_cv_lib_soname_SDL2="libSDL2.dylib"
export DYLD_FALLBACK_LIBRARY_PATH="$WORK_DIR/shared-lib:/usr/lib"

../sources/wine/configure \
  --build=x86_64-apple-darwin \
  --host=x86_64-apple-darwin \
  --prefix="$WORK_DIR/install-prefix" \
  --enable-archs=i386,x86_64 \
  --with-mingw \
  --with-freetype \
  --with-gnutls \
  --with-sdl \
  --with-vulkan \
  --without-x --without-wayland --without-alsa --without-pulse --without-oss \
  --without-dbus --without-udev --without-sane --without-gphoto --without-v4l2 \
  --without-capi --without-cups --without-krb5 --without-netapi --without-pcsclite \
  --without-gstreamer --without-ffmpeg --without-usb --without-pcap \
  --disable-tests

# Sanitize SONAME_LIB* entries if otool -L returned version strings without slash prefixes
python3 - <<'PY'
import re
p = "include/config.h"
s = open(p).read()
s2 = re.sub(r'#define (SONAME_LIB\w+) "([^"]+)"', lambda m: f'#define {m.group(1)} "{m.group(2).strip().split()[0]}"', s)
open(p, "w").write(s2)
PY

# Expose x86_64 dylibs in obj-wine so sfnt2fon builds fonts cleanly under SIP
ln -sf "$WORK_DIR/shared-lib/"*.dylib "$WORK_DIR/obj-wine/"
make -j"$NCPU"
make install
rm -f "$WORK_DIR/obj-wine/"*.dylib

echo "==> [5/7] Bundling runtime dylibs, GStreamer.framework, and fixing @rpath..."
cp -a "$WORK_DIR/shared-lib/"*.dylib "$INSTALL_DIR/lib/"
if [ ! -e "$INSTALL_DIR/lib/GStreamer.framework" ]; then
  cp -cR "$WORK_DIR/shared-lib/GStreamer.framework" "$INSTALL_DIR/lib/GStreamer.framework"
fi

# Integrate winegstreamer + matched Media Foundation PE set for Apple VideoToolbox BGA decoding
if [ -f "$BASELINE_WINE/lib/wine/x86_64-unix/winegstreamer.so" ]; then
  cp -f "$BASELINE_WINE/lib/wine/x86_64-unix/winegstreamer.so" "$INSTALL_DIR/lib/wine/x86_64-unix/winegstreamer.so"
  chmod 755 "$INSTALL_DIR/lib/wine/x86_64-unix/winegstreamer.so"
  install_name_tool -add_rpath "@loader_path/../../GStreamer.framework/Versions/1.0/lib" \
    "$INSTALL_DIR/lib/wine/x86_64-unix/winegstreamer.so" 2>/dev/null || true
  for dll in winegstreamer.dll mfplat.dll mfreadwrite.dll mf.dll msvproc.dll mfsrcsnk.dll; do
    for arch in x86_64-windows i386-windows; do
      [ -f "$BASELINE_WINE/lib/wine/$arch/$dll" ] && cp -f "$BASELINE_WINE/lib/wine/$arch/$dll" "$INSTALL_DIR/lib/wine/$arch/$dll"
    done
  done
  # Apply MFCreateDXGIDeviceManager -> E_NOTIMPL on the matched mfplat.dll so Unity 6 BGA uploads directly to DXMT Metal
  python3 - "$INSTALL_DIR/lib/wine/x86_64-windows/mfplat.dll" <<'PY'
import struct, sys
dll = sys.argv[1]
data = bytearray(open(dll, "rb").read())
pe_off = struct.unpack_from("<I", data, 0x3C)[0]
num_sec = struct.unpack_from("<H", data, pe_off + 6)[0]
opt_sz = struct.unpack_from("<H", data, pe_off + 20)[0]
opt_off = pe_off + 24
exp_rva = struct.unpack_from("<I", data, opt_off + 112)[0]
secs = [struct.unpack_from("<IIII", data, opt_off + opt_sz + i * 40 + 8) for i in range(num_sec)]
def rva_to_off(rva):
    for vsz, va, rsz, ra in secs:
        if va <= rva < va + max(vsz, rsz):
            return ra + (rva - va)
    raise ValueError(hex(rva))
eo = rva_to_off(exp_rva)
num_names = struct.unpack_from("<I", data, eo + 24)[0]
funcs_rva, names_rva, ords_rva = struct.unpack_from("<III", data, eo + 28)
fo, no, oo = rva_to_off(funcs_rva), rva_to_off(names_rva), rva_to_off(ords_rva)
for i in range(num_names):
    noff = rva_to_off(struct.unpack_from("<I", data, no + i * 4)[0])
    if data[noff:data.index(0, noff)] == b"MFCreateDXGIDeviceManager":
        ord_idx = struct.unpack_from("<H", data, oo + i * 2)[0]
        target = rva_to_off(struct.unpack_from("<I", data, fo + ord_idx * 4)[0])
        data[target:target+6] = bytes([0xB8, 0x01, 0x40, 0x00, 0x80, 0xC3])
        open(dll, "wb").write(data)
        print("    Patched mfplat.dll MFCreateDXGIDeviceManager -> E_NOTIMPL for DXMT BGA playback.")
        break
PY
fi

# Rewrite bare dylib dependencies to @rpath so binaries run cleanly without DYLD_FALLBACK_LIBRARY_PATH
python3 - "$INSTALL_DIR" <<'PY'
import glob, os, subprocess, sys
wine_dir = sys.argv[1]
lib_dir = os.path.join(wine_dir, "lib")
known = set(os.path.basename(p) for p in glob.glob(os.path.join(lib_dir, "*.dylib")))
for path in glob.glob(os.path.join(wine_dir, "bin", "*")) + glob.glob(os.path.join(wine_dir, "lib", "wine", "x86_64-unix", "*.so")) + glob.glob(os.path.join(lib_dir, "*.dylib")):
    if os.path.islink(path) or not os.path.isfile(path):
        continue
    out = subprocess.run(["otool", "-L", path], capture_output=True, text=True).stdout
    if "is not an object file" in out or not out:
        continue
    changes = [(d, f"@rpath/{d}") for line in out.splitlines()[1:] for d in [line.strip().split(" ")[0]] if "/" not in d and d in known]
    if changes:
        os.chmod(path, os.stat(path).st_mode | 0o200)
        cmd = ["install_name_tool"] + [x for old, new in changes for x in ("-change", old, new)] + [path]
        subprocess.run(cmd, stderr=subprocess.DEVNULL)
for b in ["wine", "wineserver"]:
    subprocess.run(["install_name_tool", "-add_rpath", "@loader_path/../lib", os.path.join(wine_dir, "bin", b)], stderr=subprocess.DEVNULL)
for so in glob.glob(os.path.join(wine_dir, "lib", "wine", "x86_64-unix", "*.so")):
    subprocess.run(["install_name_tool", "-add_rpath", "@loader_path/../..", so], stderr=subprocess.DEVNULL)
for dl in glob.glob(os.path.join(lib_dir, "*.dylib")):
    if not os.path.islink(dl):
        subprocess.run(["install_name_tool", "-add_rpath", "@loader_path", dl], stderr=subprocess.DEVNULL)
PY

echo "==> [6/7] Overlaying DXMT builtin DLLs & building MacCoreASIO..."
DXMT_SUB="$(find "$DXMT_ROOT" -type d -name "x86_64-windows" | head -n 1 | xargs dirname)"
for f in d3d11.dll dxgi.dll winemetal.dll; do
  [ -f "$DXMT_SUB/x86_64-windows/$f" ] && cp -f "$DXMT_SUB/x86_64-windows/$f" "$INSTALL_DIR/lib/wine/x86_64-windows/$f"
done
for f in d3d11.dll dxgi.dll; do
  [ -f "$DXMT_SUB/i386-windows/$f" ] && cp -f "$DXMT_SUB/i386-windows/$f" "$INSTALL_DIR/lib/wine/i386-windows/$f"
done
cp -f "$DXMT_SUB/x86_64-unix/winemetal.so" "$INSTALL_DIR/lib/wine/x86_64-unix/winemetal.so"
chmod 755 "$INSTALL_DIR/lib/wine/x86_64-unix/winemetal.so"

"$REPO_ROOT/driver/maccoreasio/build.sh" "$INSTALL_DIR"
rm -rf "$REPO_ROOT/driver/maccoreasio/build"

echo "==> [7/7] Cleaning up temporary build directory..."
rm -rf "$WORK_DIR"
echo "Custom DJMAX-Mac engine installed at: $INSTALL_DIR"
"$INSTALL_DIR/bin/wine" --version
