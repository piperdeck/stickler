# Indentation

Indenting lines, and moving them with what's nested under them.

- **Indent and outdent** the line with the caret, or every line the selection touches. A line's nested lines (the deeper-indented lines under it) always come along.
- Indenting never pushes nested lines that are already more than one level deeper than their parent any further in.
- **The Tab key** indents and outdents (with Shift), unless [settings](settings.md) say Tab types a tab character; then other commands indent and outdent. In a table, Tab moves between cells, and in a [math](math.md) area it moves between numbers.
- **Moving lines** up or down moves the line with the caret, or every line the selection touches, with their nested lines, hopping over a neighbour at the same level together with whatever is nested under it, never landing in between.
- **Pasting** lines puts them at the level of the line they're pasted on, keeping how much deeper each was than the others.
- Indentation also nests [quotes](quotes.md) and restarts [numbered lists](numbered-lists.md), and decides what [folding](folding.md) hides.

## Data

Leading tab characters in each paragraph: one per level. See `format/NoteFormat.md`, "Text".

## Changes

- Before 2026-11-19 — Indenting and moving lines, from the start.
- 2026-11-20 — Indenting and moving lines always bring nested lines along, and moved lines hop over a neighbour's nested lines.
- 2026-12-04 — Tab can type a tab character. Indenting doesn't push over-indented lines further. Pasted lines take the level of the line they're pasted on. Spec written, from the Mac app, in the specs reorganisation.
