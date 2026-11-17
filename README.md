# Stickler

A small native macOS replacement for Stickies. Notes are plain text with bold and italic, they save themselves, and closing one moves it to a searchable archive.

## Build and install

Requires macOS 14 or later and the Xcode Command Line Tools (full Xcode is not needed).

```sh
scripts/build.sh            # builds build/Stickler.app
scripts/build.sh install    # also copies it to /Applications
```

## Using it

| To do this | Do this |
| --- | --- |
| New note | ⌘N |
| Bold, italic | ⌘B, ⌘I |
| Bigger or smaller text (whole note) | ⌘+ / ⌘− (⌘0 resets) |
| Start a bullet list | Type `*` or `-`, then a space, at the start of a line |
| Start a checklist | Type `-[` (or `- [`) at the start of a line |
| Inline code | Type `` ` `` around the text, or select it and type `` ` `` |
| Code block | Type ```` ``` ```` on its own line and press Return, or select whole lines and type `` ` `` |
| Wrap a selection in brackets or quotes | Select it and type `(`, `[`, `{`, `"`, `'` or `` ` `` |
| Check an item off | Click its circle, or ⇧⌘U |
| Indent, outdent | Tab, Shift-Tab |
| End a list | Press Return on an empty item |
| Archive a note | Close it (⌘W) |
| Search the archive | ⇧⌘A |
| Keep a note above other windows | Window ▸ Float on Top (⌥⌘F) |

Brackets, quotes and backticks close themselves as you type; typing the closing character steps over the one that was added for you, and Backspace on an empty pair removes both. The title bar, close button included, stays out of sight until the pointer reaches the top edge of a note; drag that bar to move the note.

There is no Save command. Notes are written to disk a moment after you stop typing, when a note loses focus, and when you quit. Open notes come back where you left them. Closing an empty note discards it.

In the archive, double-click a note (or press Return) to put it back on the desktop, or press Delete to remove it for good.

## Where notes live

Each note is one JSON file in `~/Library/Application Support/Stickler/Notes/`. The text is stored as-is: leading tabs are indentation, and a line starting with `• `, `[ ] ` or `[x] ` is a bullet or checklist item.

## Development

```sh
swift run SticklerChecks                  # editor, storage and app behavior checks
swift run SticklerChecks snapshot out/    # render the windows to PNGs
STICKLER_NOTES_DIR=/tmp/notes swift run Stickler   # run against a scratch notes folder
```

The app icon is designed in `Resources/Stickler.icon` with Icon Composer. Without Xcode it can't be compiled the usual way, so `scripts/build.sh` renders it with Icon Composer's `ictool` into `Resources/AppIcon.icns` whenever the `.icon` changes. Commit the regenerated `.icns` along with the `.icon`.

The code is in `Sources/SticklerKit`. `NoteTextView` holds the editing behavior, `NoteStyler` derives all display attributes from the text, and `NoteStore` handles persistence.
