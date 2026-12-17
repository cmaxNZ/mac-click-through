#!/bin/bash
# build_app.sh — assemble mac-click-through.app from a SwiftPM release build.
# Run on macOS only (spec-code.md §8). Ad-hoc signed; TCC re-grants per rebuild.
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="MacClickThrough"
BUNDLE_ID="nz.cmax.click-through"
VERSION="${VERSION:-0.1.0}"
BUILD_DIR=".build/release"
APP_DIR="dist/${APP_NAME}.app"

echo "==> swift build -c release"
swift build -c release

echo "==> assembling ${APP_DIR}"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BUILD_DIR/mac-click-through" "$APP_DIR/Contents/MacOS/mac-click-through"

cat > "$APP_DIR/Contents/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>            <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>     <string>Click Through</string>
    <key>CFBundleIdentifier</key>      <string>${BUNDLE_ID}</string>
    <key>CFBundleExecutable</key>      <string>mac-click-through</string>
    <key>CFBundlePackageType</key>     <string>APPL</string>
    <key>CFBundleShortVersionString</key> <string>${VERSION}</string>
    <key>CFBundleVersion</key>         <string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key>  <string>14.0</string>
    <key>LSUIElement</key>             <true/>
    <key>NSPrincipalClass</key>        <string>NSApplication</string>
</dict>
</plist>
PLIST

echo "==> ad-hoc codesign"
codesign --force --deep --sign - "$APP_DIR"

echo "==> zipping for distribution"
ZIP_PATH="dist/${APP_NAME}-${VERSION}.zip"
rm -f "$ZIP_PATH"
ditto -c -k --keepParent "$APP_DIR" "$ZIP_PATH"

echo "==> OK: $APP_DIR + $ZIP_PATH (version ${VERSION})"