# Stickler sync format

**Mapping version 1.** How a note ([NoteFormat.md](NoteFormat.md)) is kept in Automerge documents for Stickler Server (`specs/Stickler Server.md`, "How notes merge"). The server reads notes back with this mapping too (for the admin panel and export) but never writes them. The macOS app's `apps/macos/Sources/SticklerSync/NoteSync.swift` is the reference implementation, Android's is `apps/android/app/src/main/java/app/stickler/android/sync/NoteSync.kt`, and the fixtures in [`fixtures/sync/`](fixtures/sync) are the tests. When this document and the fixtures disagree, the fixtures win.

The server protocol will be written down here too (step 3 of "Building it").

## Documents

A note is kept in two kinds of document:

- **The shared document**, one per note, whose ID is the note's UUID. Everyone the note is shared with syncs it.
- **A personal document** for each person and note, which only that person's devices sync. It holds the keys that are each person's own. The server makes it (with its empty `props` and `collapsed`, so no two devices ever make them at once) when the note is created or shared with that person, chooses its ID, and lists it with the note.

Keys that are **each device's own** (`frame`, `pinned`, `collapsedToBar`) are in neither. A device keeps them in its own copy of the note, and a note that arrives on a device for the first time has the defaults.

| Note key | Where |
| --- | --- |
| `text`, and `bold`, `italic`, `strikethrough`, `highlights` | Shared: `text` and its marks |
| `links`, `images`, `widgets`, `tables`, `stamps`, `checklist`, `anchors` | Shared: `objects`, placed by marks |
| `color`, `fontSize`, `archivedAt`, `closed`, `starred` | Personal: `props` |
| `collapsed` | Personal: `collapsed`, as cursors |
| `trashedAt` | Shared `props` when the owner trashed the note, otherwise personal `props` |
| `frame`, `pinned`, `collapsedToBar` | Neither |
| Everything else (`id`, `createdAt`, `modifiedAt`, `customTitle`, `font`, `smartChecklists`, and every key the app doesn't know) | Shared: `props` |

A device that has a note but not its shared document (it had the note before it connected) loads the server's document and applies its note to it as a change. It never makes a second document for a note the server already has, since two documents' root `text` objects can't merge.

## The shared document

```
text      Text   the note's text, with marks
objects   Map    "<list>/<key>" → Map: one object's fields
props     Map    every other shared key → its JSON value
```

All three are made with the document, so no device ever makes them concurrently with another, which would lose one side.

**Offsets.** The note format counts UTF-16 code units. A document counts in whatever its text encoding is: unicode scalars for any document loaded from bytes, and for those made by `automerge-repo-swift` and `automerge-java`. Every app converts each offset in one place (`Offsets` in both apps).

### Formatting

`bold`, `italic` and `strikethrough` are marks of those names with the value `true`, and `highlights` are marks named `highlight` whose value is the color. They expand after (`expand: after`): text typed at the end of a run takes its formatting, as on the Mac, where formatting comes from the character before the caret. Removing formatting is a mark with the value `null` and no expansion.

Read back, each name's marks become its list in text order, with touching runs of the same value joined. That's the format's canonical order.

Marks with names an app doesn't know are left as they are, and so are marks for objects in lists it doesn't know.

### Objects

Each object in `links`, `images`, `widgets`, `tables`, `stamps`, `checklist` and `anchors` is an entry in `objects`, keyed by its list, `/` and a random key (16 lowercase hex digits): `links/3f2a9c1b77d04e15`. The entry holds the object's fields as they are in the note, except `location`, nested objects and arrays as Automerge maps and lists.

Its place is a **one-character mark named for its key**, with the value `true` and no expansion:

- on its U+FFFC, for links, images, widgets, tables, stamps, and checklist `done` and `copy` marks,
- on its paragraph's first character, for anchors and checklist `item` marks. Read back, these are wherever that paragraph now starts, even when the mark has ended up mid-paragraph (someone typed at its start).

An object at the very end of the text, where there's no character to mark (an anchor on an empty last paragraph), has no mark and keeps `"location": "end"` in its entry. Read back, that's the start of the last paragraph.

Deleting the character deletes its mark, so the object goes with it: an entry with no mark is skipped when reading, and removed by the next save.

Read back, each list is sorted by location (then by key).

**Tables:** a table's `cells` is a list of rows, each a list of Automerge texts, so typing in different cells, or in the same cell, merges character by character. Adding or removing rows and columns changes the lists. Everything else in a table (`formatting`, the objects in its cells, sizes) is plain values. So a cell's formatting and objects keep their offsets: when two people edit the same cell at once, they can end up slightly off. Mapping version 2 could make them marks too.

### Other keys

`props` holds every other shared key with its JSON value: strings, numbers (whole numbers as integers, others as floats), booleans, `null`, and objects and arrays as Automerge maps and lists. Since maps merge key by key, two people changing different keys, or different keys of the same object, both win.

**Two people changing the same key at once:** Automerge keeps both values and picks one, the same one on every device, but not necessarily the later edit. That's what happens for every key but one: `modifiedAt` reads back as the **latest** of its values (they're ISO 8601 strings in UTC, so the latest sorts last), since a note that saved at 10:00 on one device and 9:00 on another was modified at 10:00. The next save writes it as a single value again.

## The personal document

```
props      Map    this person's own keys → their JSON values
collapsed  List   one entry per folded paragraph
```

Each fold is the bytes of an Automerge **cursor** into the shared document's `text`, at the paragraph's first character, or the string `"end"` for a paragraph at the very end of the text. A cursor survives its character being deleted by moving to a neighbour, and one that lands mid-paragraph means that paragraph. Read back, folds are sorted, without repeats.

**Trash:** when the owner trashes a note, `trashedAt` goes in the shared `props`, so it's trashed for everyone, and restoring it removes it. When anyone else trashes it, it goes in their personal `props`. Read back, the shared `trashedAt` wins.

A personal document that's still empty (a note just shared with them) reads with no personal keys, so the note has the format's defaults until their device writes theirs.

## Saving

On each save, a device writes its note into the documents as the **difference** from what they hold, so a save that changed one word changes one word:

- `text` as its difference from the document's: Automerge's `updateText` on the Mac (by grapheme), and a longest-common-subsequence diff by code point on Android, whose binding has no `updateText`. They can make different changes for the same edit, which merge the same way.
- Formatting by comparing each character's marks with the note's ranges, and marking only the runs that differ.
- Objects by matching the note's to the document's by list and location (after the text change has moved them). A match keeps its key, its fields are updated key by key, and its mark is moved if it isn't where it should be (a paragraph's mark that drifted). Objects with no match are added, and the document's unmatched ones removed.
- Maps key by key, and texts in table cells with `updateText`. Other lists are replaced whole when they differ.
- Folds are rewritten when they differ.

All of it is **one change** per document (one commit), so a save syncs as one message. Applying a note that hasn't changed changes nothing.

Reading the documents back gives a note in the format's canonical form, which is how every app writes its note file.

## Fixtures

[`fixtures/sync/`](fixtures/sync) holds:

- `<name>.<app>.shared.automerge` and `<name>.<app>.personal.automerge`: each app's documents (`mac`, `android`) for each note in [`fixtures/notes/`](fixtures/notes). Every app, and the server, reads **every app's** back as that note, byte for byte (the device's own keys taken from the note file), so a document one app writes in a way another misreads fails a check.
- `merges/<scenario>/`: `base.json`, and `a.json` and `b.json` made from it on two devices at once. Every app writes `base` into new documents, saves them, applies `a` and `b` to two forks of them, merges, and reads the result back as `merged.json`, byte for byte, with the device's own keys taken from `base`. Two sides never change the same key, since which side Automerge picks then depends on the documents' random actor IDs, except `modifiedAt`, whose rule decides (`modified-at`).

Every app also checks that each note fixture goes into new documents and reads back as itself, byte for byte, both in memory and after saving and loading the documents, as one change each, and that applying it again changes nothing.

On the Mac, `swift run SticklerChecks Sync` runs these checks, and `swift run SticklerChecks sync-fixtures` rewrites the Mac's documents, the merge inputs (in the Mac's form) and each `merged.json`. On Android, `./gradlew :app:testDebugUnitTest` runs them, and `STICKLER_WRITE_SYNC_FIXTURES=1 ./gradlew :app:testDebugUnitTest --tests '*SyncMappingTest*' --rerun` rewrites Android's documents. Review the diff: the documents change on every run (new actor IDs and times), so only commit them when the mapping changed, and then from every app.

## Versions

The mapping version is recorded here. A document doesn't record it: mapping version 1 is any document without a `version` key at its root. A change that an app on the older mapping would read wrongly, or write in a way that loses something, adds that key and bumps the version.
