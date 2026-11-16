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
| Start a bullet list | Type `*` then a space at the start of a line |
| Start a checklist | Type `-[` at the start of a line |
| Check an item off | Click its circle, or ⇧⌘U |
| Indent, outdent | Tab, Shift-Tab |
| End a list | Press Return on an empty item |
| Archive a note | Close it (⌘W) |
| Search the archive | ⇧⌘A |
| Keep a note above other windows | Window ▸ Float on Top (⌥⌘F) |
| Collapse a note to its title | Double-click its title bar (⌥⌘M) |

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

The code is in `Sources/SticklerKit`. `NoteTextView` holds the editing behavior, `NoteStyler` derives all display attributes from the text, and `NoteStore` handles persistence.
