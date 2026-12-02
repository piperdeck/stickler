# Format changelog

One entry per `formatVersion` of the note format ([NoteFormat.md](NoteFormat.md)). A major version is a change an older app can't safely ignore; a minor version adds things older apps keep, as unknown keys, and can ignore.

## 1 - 2026-12-02

The note format as the macOS app wrote it at 0.4 and after, written down: note files, text structure, links, images, widgets, numbered lists, tables, date stamps, anchors and smart checklists. Old keys still read: `floating` (now `pinned`), the `wc` widget kind (now `count`) and a count's `characters` flag (now `mode`).
