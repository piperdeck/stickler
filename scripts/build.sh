#!/bin/bash
# Builds build/Stickler.app.  Usage: scripts/build.sh [install]
#   install  also copies the app to /Applications
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Stickler.app"

echo "▸ Compiling"
swift build -c release --product Stickler
BIN="$(swift build -c release --show-bin-path)/Stickler"

# The icon is designed in Resources/Stickler.icon (Icon Composer). Compiling it the usual way
# needs Xcode's actool, so instead Icon Composer's ictool renders it, and the result is
# committed as Resources/AppIcon.icns. It's regenerated whenever the .icon changes.
ICTOOL="/Applications/Icon Composer.app/Contents/Executables/ictool"
ICON_SRC="Resources/Stickler.icon"
if [ ! -f Resources/AppIcon.icns ] || [ -n "$(find "$ICON_SRC" -newer Resources/AppIcon.icns -print -quit)" ]; then
    if [ -x "$ICTOOL" ]; then
        echo "▸ Rendering icon from $ICON_SRC"
        rm -rf build/AppIcon.iconset && mkdir -p build
        "$ICTOOL" "$ICON_SRC" --export-image --output-file build/AppIcon-render.png \
            --platform macOS --rendition Default --width 1024 --height 1024 --scale 1 >/dev/null
        swift scripts/make-icon.swift build/AppIcon-render.png build/AppIcon.iconset
        iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns
    elif [ ! -f Resources/AppIcon.icns ]; then
        echo "✗ Resources/AppIcon.icns is missing and Icon Composer isn't installed to render it" >&2
        exit 1
    else
        echo "▸ Icon Composer not found; using the existing Resources/AppIcon.icns"
    fi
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
