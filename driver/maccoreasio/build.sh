#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WINE_DIR="${1:-$HOME/Library/Application Support/DJMAXMac/Engines/wine-djmax-patched}"
BUILD_DIR="$SCRIPT_DIR/build"

if [ ! -x "$WINE_DIR/bin/winegcc" ]; then
  echo "ERROR: winegcc not found under $WINE_DIR/bin"
  exit 1
fi

mkdir -p "$BUILD_DIR"
cd "$BUILD_DIR"
export TMPDIR="$BUILD_DIR"
export PATH="/opt/homebrew/bin:$WINE_DIR/bin:$PATH"

echo "==> [1/2] Building x86_64-unix/maccoreasio.so (macOS CoreAudio Real-Time UnixLib)..."
clang -arch x86_64 -O3 -Wall -Wextra -Werror -fPIC -shared \
  -install_name @rpath/maccoreasio.so \
  -o "$BUILD_DIR/maccoreasio.so" \
  "$SCRIPT_DIR/unix_coreaudio.c" \
  -framework CoreAudio -framework AudioToolbox -framework CoreFoundation

echo "==> [2/2] Building x86_64-windows/maccoreasio.dll (Wine Builtin COM IASIO 2.3 DLL)..."
"$WINE_DIR/bin/winegcc" \
  -b x86_64-w64-mingw32 \
  -Wl,--wine-builtin -shared \
  -O2 -Wall -Wextra \
  -I"$WINE_DIR/include" \
  -I"$SCRIPT_DIR" \
  "$SCRIPT_DIR/maccoreasio.spec" \
  "$SCRIPT_DIR/maccoreasio.c" \
  -L"$WINE_DIR/lib/wine/x86_64-windows" \
  -lntdll -lole32 -ladvapi32 -luuid -lkernel32 \
  -o "$BUILD_DIR/maccoreasio.dll"

echo "==> Installing MacCoreASIO into $WINE_DIR/lib/wine/..."
cp -f "$BUILD_DIR/maccoreasio.so" "$WINE_DIR/lib/wine/x86_64-unix/maccoreasio.so"
chmod 755 "$WINE_DIR/lib/wine/x86_64-unix/maccoreasio.so"
cp -f "$BUILD_DIR/maccoreasio.dll" "$WINE_DIR/lib/wine/x86_64-windows/maccoreasio.dll"

echo "==> Built & installed MacCoreASIO successfully!"
ls -lh "$WINE_DIR/lib/wine/x86_64-unix/maccoreasio.so" "$WINE_DIR/lib/wine/x86_64-windows/maccoreasio.dll"
