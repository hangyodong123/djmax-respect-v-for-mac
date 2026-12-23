#!/usr/bin/env bash
set -euo pipefail

# Packages the compiled SwiftUI `DJMAXLauncher` binary into a native macOS `.app` bundle
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="DJMAX Launcher.app"
DIST_DIR="$ROOT_DIR/dist"
APP_DIR="$DIST_DIR/$APP_NAME"

echo "==> Building DJMAXLauncher & djmax-cli (Release)..."
swift build --disable-sandbox -c release --package-path "$ROOT_DIR"

BIN_DIR="$(swift build --disable-sandbox -c release --package-path "$ROOT_DIR" --show-bin-path)"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

cp "$BIN_DIR/DJMAXLauncher" "$APP_DIR/Contents/MacOS/DJMAXLauncher"
cp "$BIN_DIR/djmax-cli" "$APP_DIR/Contents/Resources/djmax-cli"
cp "$ROOT_DIR/scripts/install-engine.sh" "$APP_DIR/Contents/Resources/install-engine.sh"
chmod +x "$APP_DIR/Contents/MacOS/DJMAXLauncher" "$APP_DIR/Contents/Resources/djmax-cli" "$APP_DIR/Contents/Resources/install-engine.sh"

cat > "$APP_DIR/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>ko</string>
    <key>CFBundleExecutable</key>
    <string>DJMAXLauncher</string>
    <key>CFBundleIdentifier</key>
    <string>org.djmaxmac.launcher</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>DJMAX Launcher</string>
    <key>CFBundleDisplayName</key>
    <string>DJMAX Mac Launcher</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.games</string>
</dict>
</plist>
PLIST

# Ad-hoc codesign for clean local Apple Silicon execution
codesign --force --deep --sign - "$APP_DIR" >/dev/null 2>&1 || true

echo "==> Packaged native macOS app at: $APP_DIR"

if [ -d "/Applications/$APP_NAME" ] && [ -w "/Applications" ] && [ -w "/Applications/$APP_NAME" ]; then
    rm -rf "/Applications/$APP_NAME"
    cp -R "$APP_DIR" "/Applications/$APP_NAME"
    echo "==> Synced existing install at: /Applications/$APP_NAME"
fi
