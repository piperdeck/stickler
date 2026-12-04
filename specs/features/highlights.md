# Highlights

Highlighting text like a highlighter pen, in one of five colors.

- **Colors:** yellow, green, blue, pink and purple, each bright enough to show on every note color, in light and dark mode.
- **The highlighter** uses the color picked last (yellow to begin with). Picking another color sets it for next time. While highlighting is on, the highlighter shows its color.
- Highlighting applies to the selection, or to what's typed next, and **carries on** as you type after highlighted text, like bold. A new line starts without it. While what's typed will be highlighted, a dot of the color hangs from the foot of the caret.
- **Recolor or remove** a whole highlight from anywhere inside it, without selecting it first. A selection can be highlighted in any color directly.
- Code is never highlighted ([formatting](formatting.md)'s rules apply). Highlights work in [table cells](table-cells.md) too.
- **Copied to other apps:** `==like this==` in plain text (as Markdown editors such as Obsidian write it) and a background color in rich text. Pasting `==text==` highlights it. [Export](export.md) writes `==` too.
- A highlight color an app doesn't know shows as yellow, and is saved as yellow.

## Data

`highlights` in the note file: `[location, length, color]`, sorted; two touching highlights only when their colors differ. In table cells, `highlight-<color>` in `formatting`. The highlighter's color is a synced [setting](settings.md).

## Changes

- 2026-11-28 — Highlights in five colors, carrying on as you type, recolored from anywhere inside, copied and pasted as `==Markdown==`.
- 2026-12-04 — Spec written, from the Mac app, in the specs reorganisation.
