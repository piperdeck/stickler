#!/bin/bash
# The Mac app moved to apps/macos. Copies of `Update Stickler.command` from before the move
# still run this, so it passes them on.
exec "$(dirname "$0")/../apps/macos/scripts/build.sh" "$@"
