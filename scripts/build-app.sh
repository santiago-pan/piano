#!/bin/zsh
# Builds "build/Grand Piano.app". The app reads the 1.8 GB sample set from
# ~/Library/Application Support/Grand Piano/Samples (no copy inside the app).
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"

swift build -c release
APP="build/Grand Piano.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Piano "$APP/Contents/MacOS/Piano"
cp -R Resources/Songs "$APP/Contents/Resources/Songs"

# App icon from Resources/AppIcon-1024.png (redraw it with scripts/make-icon.swift)
ICONSET="build/AppIcon.iconset"
rm -rf "$ICONSET" && mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
    sips -z $s $s Resources/AppIcon-1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s * 2)) $((s * 2)) Resources/AppIcon-1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Grand Piano</string>
    <key>CFBundleDisplayName</key><string>Grand Piano</string>
    <key>CFBundleIdentifier</key><string>local.grandpiano</string>
    <key>CFBundleExecutable</key><string>Piano</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>LSApplicationCategoryType</key><string>public.app-category.music</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "Built $ROOT/$APP"
