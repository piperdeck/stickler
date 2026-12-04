# Formatting

Bold, italic and strikethrough on ranges of text, and clearing them. [Highlights](highlights.md) and [inline code](code.md) have their own specs, but follow the rules here.

## Behaviour

- **Bold, italic, strikethrough** apply to the selection, or, with no selection, to what's typed next. Applied to several selections ([multi-cursor](multi-cursor.md)), they apply to all of them.
- **Carrying on:** typing straight after formatted text carries the formatting on. A new line starts without it: formatting stays on its line.
- **The caret shows what's coming:** it's thicker for bold, leans for italic, and has a small ~ across its middle for strikethrough.
- **Struck-through text** is drawn a little fainter than quoted text (a checked item stays as faint as the rest of the item). Strikethrough leaves list markers and heading marks alone.
- **Clear Formatting** takes bold, italic, strikethrough and highlighting off the selection, off what's typed next, or off all the text of selected table cells. Code, headings, lists, quotes and links stay.
- **Code is never formatted.** Turning text into code removes its formatting (so it doesn't come back when the backticks go), and turning formatting on takes code off: inline code in the selection loses its backticks, and a caret in inline code steps out of it (before it from its start, past it from anywhere else). In a code block, formatting isn't available at all.
- Formatting works the same in [table cells](table-cells.md).
- Copied to other apps: `**bold**`, `*italic*`, `~~strikethrough~~` in plain text, and real formatting in rich text. Pasting those Markdown forms formats the text ([copy-and-paste](copy-and-paste.md)).

## Data

`bold`, `italic` and `strikethrough` in the note file: sorted, non-overlapping UTF-16 ranges. In table cells, `formatting`. See `format/NoteFormat.md`.

## Changes

- Before 2026-11-19 — Bold and italic, from the start.
- 2026-11-28 — Strikethrough, with its ~ caret. Clear Formatting. Code never keeps formatting, and turning formatting on turns code off.
- 2026-12-03 — Formatting applies at every selection with several cursors.
- 2026-12-04 — A code block is a text style: formatting is unavailable in one. Spec written, from the Mac app, in the specs reorganisation.
