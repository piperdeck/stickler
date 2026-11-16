#!/bin/bash
# Builds build/Stickler.app.  Usage: scripts/build.sh [install]
#   install  also copies the app to /Applications
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Stickler.app"

echo "▸ Compiling"
swift build -c release --product Stickler
BIN="$(swift build -c release --show-bin-path)/Stickler"

if [ ! -f Resources/AppIcon.icns ]; then
    echo "▸ Drawing icon"
    swift scripts/make-icon.swift build/AppIcon.iconset >/dev/null
    iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns
fi

echo "▸ Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Stickler"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP" 2>/dev/null

if [ "${1:-}" = "install" ]; then
    echo "▸ Installing to /Applications"
    osascript -e 'tell application id "app.stickler.Stickler" to quit' >/dev/null 2>&1 || true
    rm -rf /Applications/Stickler.app
    ditto "$APP" /Applications/Stickler.app
    echo "✓ Installed. Open it with: open -a Stickler"
else
    echo "✓ Built $APP"
fi
