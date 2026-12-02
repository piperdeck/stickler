#!/bin/bash
# Double-click in Finder to download the latest Stickler, build it and install it.
# Works from inside a copy of the repo, or on its own: it then keeps the repo in ~/Stickler.
set -euo pipefail

echo "Updating Stickler…"

# git and swift come with Apple's Command Line Tools; asking for them shows the install dialog.
if ! xcode-select -p >/dev/null 2>&1; then
    xcode-select --install >/dev/null 2>&1 || true
    echo
    echo "✗ Stickler needs Apple's Command Line Tools to build."
    echo "  Click Install in the dialog that just opened, wait for it to finish,"
    echo "  then double-click this file again."
    exit 1
fi

HERE="$(cd "$(dirname "$0")" && pwd)"
if [ -x "$HERE/scripts/build.sh" ] && git -C "$HERE" rev-parse >/dev/null 2>&1; then
    REPO="$HERE"
else
    REPO="$HOME/Stickler"
    if [ ! -d "$REPO/.git" ]; then
        echo "▸ Downloading Stickler into $REPO"
        git clone https://github.com/piperdeck/stickler.git "$REPO"
    fi
fi
cd "$REPO"

echo "▸ Getting the latest changes"
if ! git pull --ff-only; then
    echo
    echo "✗ Couldn't update the copy of Stickler in $REPO (see above)."
    echo "  Files in it may have been changed by hand. Ask the developer for help."
    exit 1
fi

scripts/build.sh install
open -a Stickler
echo
echo "✓ Stickler is up to date. You can close this window."
