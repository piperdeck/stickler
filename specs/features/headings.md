# Headings

Six levels of heading, written in the text as Markdown.

- `# ` to `###### ` (one to six `#`s and a space) typed at the start of a line makes it a heading of that level, in front of existing text too. Seven or more `#`s are text. Typed at the start of a heading, they change its level. Headings can also be set from the [text style](editing.md).
- **The marks are hidden.** A heading keeps its `#` marks in the text, but they aren't shown (in the note or in All Notes) and the caret steps over them. Backspace at a heading's start makes it body text. A selection reaching into the marks takes them all.
- Return at the start of a heading's text moves the heading down a line, leaving an empty line above.
- List items are never headings.
- Copied whole, a heading keeps its marks, so it's still a heading when pasted, here or in a Markdown editor.
- A heading's section can be [folded](folding.md): everything up to the next heading of the same or a higher level.
- Headings can be linked to ([heading-links](heading-links.md)), listed by a [table of contents](table-of-contents.md), and ignored by [widgets](widgets.md) that choose to.

## Data

Plain text: a paragraph without a list marker whose text starts with one to six `#`s and a space. See `format/NoteFormat.md`, "Text".

## Changes

- Before 2026-11-19 — Headings, from the start.
- 2026-12-03 — Heading marks hidden, with the caret stepping over them. Return at a heading's start moves it down a line.
- 2026-12-04 — Spec written, from the Mac app, in the specs reorganisation.
- 2026-12-04 — Six levels instead of three (`cross-platform/headings/changes`).
