#!/bin/bash
# Builds LapTap.app (release, ad-hoc signed) into ./build.
#   ./scripts/build-app.sh            build
#   ./scripts/build-app.sh --install  build and copy to /Applications
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
OUT="$ROOT/build"
APP="$OUT/LapTap.app"
VERSION="1.0.0"
BUILD_NUMBER="$(date +%Y%m%d%H%M)"

echo "› Building release binary"
swift build -c release --product LidSense
BIN="$(swift build -c release --show-bin-path)/LidSense"

echo "› Making icon"
mkdir -p "$OUT/tmp/AppIcon.iconset"
for size in 16 32 128 256 512; do
    sips -z $size $size scripts/icon/AppIcon-1024.png --out "$OUT/tmp/AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
    sips -z $((size * 2)) $((size * 2)) scripts/icon/AppIcon-1024.png --out "$OUT/tmp/AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$OUT/tmp/AppIcon.iconset" -o "$OUT/tmp/AppIcon.icns"

echo "› Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/LapTap"
cp "$OUT/tmp/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp LICENSE NOTICE.md "$APP/Contents/Resources/" 2>/dev/null || true
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>LapTap</string>
    <key>CFBundleDisplayName</key><string>LapTap</string>
    <!-- Kept from the LidSense name so existing settings and permissions carry over. -->
    <key>CFBundleIdentifier</key><string>app.lidsense.LidSense</string>
    <key>CFBundleExecutable</key><string>LapTap</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>Based on LidTap by Yemcube.</string>
    <key>NSBluetoothAlwaysUsageDescription</key><string>Used only for the “Bluetooth On / Off” action you mapped to a tap. LapTap doesn't scan for or connect to devices.</string>
    <key>NSAppleEventsUsageDescription</key><string>Used only for the “Dark Mode On / Off” action you mapped to a tap: LapTap asks System Events to switch the appearance.</string>
</dict>
</plist>
PLIST

# Hardened runtime blocks Apple Events unless entitled; needed only for the Dark Mode action.
cat > "$OUT/tmp/LapTap.entitlements" <<ENT
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.security.automation.apple-events</key><true/>
</dict>
</plist>
ENT

echo "› Signing (ad-hoc)"
codesign --force --deep --sign - --options runtime --timestamp=none --entitlements "$OUT/tmp/LapTap.entitlements" "$APP"
codesign --verify --strict "$APP"
rm -rf "$OUT/tmp"
echo "✓ $APP"

if [[ "${1:-}" == "--install" ]]; then
    echo "› Installing to /Applications"
    rm -rf /Applications/LidSense.app   # the app's previous name
    rm -rf /Applications/LapTap.app
    cp -R "$APP" /Applications/
    echo "✓ /Applications/LapTap.app"
fi
