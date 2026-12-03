# Stickler for Android

The Android app, built from [the spec](../../specs/Stickler%20for%20Android.md). Kotlin, Jetpack Compose with Material 3 for the screens, and a custom `EditText` (`NoteEditText`) for the note itself.

Run everything from this folder (`apps/android`).

- **Build, install and relaunch:** `scripts/build.sh` (needs a connected device or a running emulator).
- **Unit tests:** `./gradlew :app:testDebugUnitTest`. They check every note in `../../format/fixtures/notes` loads, saves back byte for byte, and exports the same Markdown as the Mac, and the sync mapping against `../../format/fixtures/sync` (see `../../format/SyncFormat.md`; `STICKLER_WRITE_SYNC_FIXTURES=1 ./gradlew :app:testDebugUnitTest --tests '*SyncMappingTest*' --rerun` rewrites Android's documents there).
- **Editor tests, on a device or emulator:** `./gradlew :app:connectedDebugAndroidTest`. They uninstall the app when they finish (and its notes with it), so run `scripts/build.sh` afterwards.

Gradle needs a JDK from 17 to 25. `scripts/build.sh` uses Android Studio's own when `JAVA_HOME` isn't set; otherwise run `export JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"` first.

## Where things are

- `format/`: the note model (`Note`, kept as its JSON object so unknown keys survive), the JSON writer that matches Apple's byte for byte (`AppleJson`), ports of the Mac's parsers (`Parsers.kt`) and Markdown export (`Markdown.kt`).
- `editor/`: `NoteEditText`, the spans that hold a note's data (`NoteContent`), the drawing of chips, images and tables (`Chips.kt`), and the display-only styling (`Styler`).
- `sync/`: the note ↔ Automerge document mapping (`NoteSync`) for Stickler Server, not used by the app yet.
- `ui/`: the Compose screens.
- `Library.kt`: the notes on disk, `<filesDir>/library/Notes`, as on the Mac.

## Cloud sync keys

None yet: no cloud provider is registered (see the spec's "Providers on Android"). When one is, its client IDs go in `local.properties` (git-ignored), and are listed here.
