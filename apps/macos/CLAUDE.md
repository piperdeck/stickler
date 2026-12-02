The macOS app. Run everything from this folder (apps/macos).

- Build and install: `scripts/build.sh install`. It quits Stickler first if it's running; otherwise quit it with `osascript -e 'quit app "Stickler"'`. Then relaunch it with `open /Applications/Stickler.app`.
- Checks: `swift run SticklerChecks` (add a name to run just the checks whose names contain it).
- The shared note fixtures in `../../format/fixtures/notes` are checked by `FormatConformanceTests`. After changing what a note saves or exports, `swift run SticklerChecks fixtures` rewrites them from this app; review the diff, and update `format/NoteFormat.md` in the same commit.
