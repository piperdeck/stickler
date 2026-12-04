# Stickler

Sticky notes that do more: lists and checklists, headings that fold, tables, images, link chips, and small widgets that add up, count and work out sums. Designed by Piper Deck and built with Claude Code.

This repository holds every Stickler app, and the note format they share.

| App | Folder | State |
| --- | --- | --- |
| macOS | [apps/macos](apps/macos) | In use. [README](apps/macos/README.md) · [Changelog](apps/macos/CHANGELOG.md) |
| Android | [apps/android](apps/android) | Being built: [spec](specs/Stickler%20for%20Android.md) · [README](apps/android/README.md) |
| Stickler Server | [apps/server](apps/server) | Being built: [spec](specs/Stickler%20Server.md) · [README](apps/server/README.md) |
| iOS, Windows, Linux | | Later |

- [format/](format) describes the note file format every app reads and writes ([NoteFormat.md](format/NoteFormat.md)), how notes sync and the server's protocol ([SyncFormat.md](format/SyncFormat.md)), and the synced settings ([Settings.md](format/Settings.md)), with fixtures each app is tested against.
- [specs/](specs) holds feature specs.
- `scripts/check-all.sh` runs every app's tests and the format checks.

Licensed under the [GPL](LICENSE).
