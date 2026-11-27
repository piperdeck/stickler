# Changelog

All notable changes to Stickler are recorded here. Each release's changes are sorted into
bugs fixed, tweaks to how existing things work, and new features.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versions
are numbered by their version branch (`v0.2`, `v0.2.1`, …).

## Unreleased

### Tweaks

- The right-click menu starts with Format, which now holds Highlight, with its colors (and Remove Highlight) under Highlight Color just below it. Right-clicking a highlight without selecting it still recolors or removes all of it, from Format ▸ Highlight Color.

### Features

- Highlighting, in yellow, green, blue, pink or purple, each readable on every note color in light and dark mode:
  - ⇧⌘H, Format ▸ Highlight Color, or the highlighter in the title bar (right-click it to pick a color). The last color picked is used next time.
  - Right-click anywhere in highlighted text to recolor or remove the whole highlight, without selecting it first.
  - Like bold, highlighting carries on as you type after highlighted text, and a dot of its color hangs from the caret while it does. A new line starts without it.
  - Copied into other apps, highlights are `==Markdown==` in plain text and a background color in rich text; pasting `==text==` highlights it. Export writes them as `==` too.
- The `:paste` widget writes out whatever you copy, in any app (its own note included), while its note is open:
  - Each copy goes where the widget is, and the widget moves on the way its arrow points. Text keeps its formatting, web addresses become chips and images come in as images.
  - Click it to choose between inserting new lines (the default) and overwriting the lines in its way. Overwriting keeps each line's indentation, list marker and heading marks and hops over images, tables and other widgets; at an `:end` it switches to inserting.
  - A dot in your accent color pulses on its chip while it watches, and a menu bar icon says how many are watching, brings Stickler forward, or deletes them all. "Pasted from your clipboard" shows briefly under the icon each time something is written.
- Images can be cropped, and the original is kept, so a crop can always be widened again or removed:
  - Right-click an image and choose Crop: the whole image shows faded around the part that's kept, over a faded note. Drag the crop's edges or corners, or drag inside it to move the image under it, then click Done (or press Return; Escape cancels).
  - Or hold ⌘ and drag an image's edge or corner to crop it in one go.
  - The note lays the image out as it'll be while you drag, so the edge you drag stays put and the image moves around it. An image that fills the width keeps filling it.
  - Remove Crop, or ⌘-double-clicking the image, shows the whole image again. Copying or saving a cropped image gives other apps just the part that's shown.
- Strikethrough, in notes and table cells:
  - ⇧⌘X, Format ▸ Strikethrough, the right-click menu's Format submenu, or the Strikethrough button in the title bar, just after Italic.
  - Struck-through text is a little fainter than quoted text, and while what you type will be struck through, a small ~ crosses the middle of the caret (thicker when bold, level when italic). Like bold, it stays on its line.
  - It's saved with the note, copied and pasted with its text, and exported and copied to other apps as `~~Markdown~~` (and as strikethrough in rich text). Code is never struck through.
- Clear Formatting (⌘\\), in the Format menu and just below Format on right-clicking, takes bold, italic, strikethrough and highlighting off the selection, off what's typed next, or off all the text of selected table cells. Code, headings, lists, quotes and links stay.

## 0.3.1 - 2026-11-20

### Features

- Math helpers in `:math` areas:
  - Type `@`, or press ⌘., for a list of everything math can do. The chosen operation is pasted in with an empty box (`□`) for each number it needs, and gets parentheses when it's put in the middle of an expression that needs them.
  - The numbers and variables a math line works with are faintly outlined. Click one to select it and type over it, and Tab / ⇧Tab move between them and the empty boxes.

## 0.3 - 2026-11-20

### Bugs

- Collapse chevrons stay the same size at every text size, so they always fit in the margin.
- macOS's own Math Results are turned off while the caret is in a `:math` area, so they no longer clash with its answers.
- Inline code at the start of a line keeps the left edge of its background, and inline code on a note's last line keeps its background's full height.

### Tweaks

- ⌥↑/⌥↓ and Tab/⇧Tab always bring a line's nested lines along, and moved lines hop over a neighbour's nested lines instead of landing among them.
- The "Disable spell checking" setting is now "Allow spell checking", on by default.
- Closing a note, and ⌘\`, go to the window you used before, rather than to pinned notes first.
- Removed Discreet floating: pinned notes no longer fade while Stickler is in the background. Collapsing a note does the job instead.

### Features

- Collapse a note down to a slim strip showing just its title, with the chevron beside the close button, Note ▸ Collapse Note, or ⌃⌘C. Rest the pointer on it and it opens for as long as you're working in it. Pinned notes can be collapsed too, and a note remembers whether it's collapsed.
- Set the size new notes start at, in Settings ▸ New Notes, by typing it or by sizing a sample note.
- Horizontal rules: type `:hr`, or `---` and Return. They copy and export as Markdown rules, and pasted Markdown rules become rules.
- Quote lines: start a line with `> `, or press ⌘', to quote it, with a bar in the margin. Quotes can nest, and they copy, export and paste as Markdown quotes.
- Tags: type `#` and a word, like `#garden`.
  - Once finished, a tag is a single object, drawn in bold on the system accent color. It can't be edited or formatted, only deleted whole.
  - The tags already used in any note are offered as you type, from the moment you type the `#`.
  - The archive's Tags menu filters by tag, and `#name` in the archive's search finds tagged notes.
  - Tags are saved, copied and exported as plain `#name` text.

## 0.2.1 - 2026-11-19

### Bugs

- Shift-click selects through an image.
- Several images copied together paste whole.
- The size items in a table's menu apply to every selected row or column, not just one.

### Tweaks

- ⌘S says notes save themselves, and saves any pending edits straight away.
- Notes have a little more margin all round.
- The Settings window eases to its new size when switching sections, instead of snapping.

### Features

- Export a note as a Markdown text file with ⌘E or the ⋯ menu, and export one or many notes from the archive.
- Show a note's file in the Finder, from the ⋯ menu.
- Clicking a `:wc` opens a popover to count words or characters, with or without spaces and widgets.
- Settings is split into General and Widgets sections, and widgets can have aliases.
- Math: factorials, scientific notation for huge and tiny answers, and a popover to show answers as fractions.
- Tables: Shift-Return breaks the line within a cell, and Option-Return and Option-Tab add a row or column and move into it.
