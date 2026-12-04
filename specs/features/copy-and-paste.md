# Copy and paste

What leaves a note when it's copied, and what pasting turns into.

## Copying to other apps

Copied text goes out as plain text in Markdown and as rich text (and HTML where the platform takes it):

- Headings keep their `#` marks; bullets are `- `, checklist items `- [ ] `/`- [x] `, numbered items `1. `, quotes `> `.
- Bold, italic, strikethrough and highlights as `**`, `*`, `~~` and `==` (and real formatting in rich text).
- Link chips as `[title](address)`, or the bare address when the chip is all that's copied. Tags as `#tag`. Date stamps as text in the stamp format (`[2026-11-19 14:30]`). Widgets as their names (`:sum`, with an arrow when not the default direction), rules as `---`.
- Tables as Markdown tables (with their formatting and links). Images as images, and a cropped image as just the part shown, as PNG.

**Plain copy** copies the selection as plain text without any of that.

## Pasting into a note

- Markdown becomes structure: headings, lists, checklists, numbered items, quotes, `**bold**`, `*italic*`, `~~strikethrough~~`, `==highlights==`, `[title](url)` links, rules, Markdown tables, and widget names on lines of their own (or a widget's [alias](widgets.md)).
- A web address becomes a [link chip](links.md), unless it's pasted into code or in the middle of other text. `#tag` becomes a [tag](tags.md), and stamp text in any of the formats [settings](settings.md) offer becomes a [date stamp](date-stamps.md).
- Images (screenshots, images copied from a browser, image files) become images.
- Nothing is converted inside a code block.
- Pasted lines take the indentation of the line they're pasted on ([indentation](indentation.md)).
- **Plain paste** pastes the clipboard's plain text exactly as it is.
- Copying within Stickler (between notes, or note and table) keeps everything: formatting, objects, image crops and settings.

## Changes

- Before 2026-11-19 — Markdown copy and paste, from the start.
- 2026-11-28 — Highlights and strikethrough copied and pasted as Markdown.
- 2026-12-04 — Plain Copy and Plain Paste. Spec written, from the Mac app, in the specs reorganisation.
