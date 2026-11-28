# Stickler

A small macOS replacement for Stickies. Designed by me (Piper Deck) and built with Claude Code. The rest of this README is currently AI generated. 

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
| Bold, italic, strikethrough, code | ⌘B, ⌘I, ⇧⌘X, ⌥⌘C (bold, italic and strikethrough are in the title bar too) |
| Clear formatting | ⌘\\ takes bold, italic, strikethrough and highlighting off the selection (or what you type next). Also in Format, and just below Format when you right-click |
| Highlight, like a highlighter pen | ⇧⌘H, or the highlighter in the title bar. It uses the color picked last (yellow to begin with); pick another from Format ▸ Highlight Color, or right-click the highlighter |
| Change a highlight's color, or remove it | Right-click anywhere on it (no need to select it) ▸ Format ▸ Highlight Color: pick a color, or Remove Highlight. Right-click a selection to highlight it in any color the same way |
| H1, H2, H3, body text | ⌥⌘1, ⌥⌘2, ⌥⌘3, ⌥⌘0 (or type `#`, `##` or `###` and a space) |
| Format from the mouse | Right-click the text ▸ Format, at the top of the menu: bold, italic, strikethrough, code, highlight (with its colors in Highlight Color), headings, lists and quotes, each ticked when it applies and shown with its shortcut |
| Bigger or smaller text (whole note) | ⌘+ / ⌘− (⌘0 resets) |
| Start a bullet list | Type `*` or `-`, then a space, at the start of a line |
| Start a checklist | Type `-[` (or `- [`) at the start of a line |
| Move checked items out of the way | Turn on Smart checklists in Settings. Checking an item checks everything under it and moves it all to a collapsed Done section at the end of its checklist (with a faded copy of any unchecked item it was under). Click Done to open it; unchecking an item there moves it back, and the ✕ beside an item deletes it. Its ⋯ menu unchecks or deletes everything in it, as does Delete at the end of the Done line |
| Quote something | Type `>` and a space at the start of a line, or ⌘' (Format ▸ Quote, or the text style button) for the selected lines. Return carries the quote on to the next line; Return on an empty quote line ends it. Tab nests a quote inside the one above it |
| Start a numbered list | Type a first label and a space at the start of a line (`1. `, `a) `, `(i) `, `A. `…), or `:numlist` and a space (or pick it from the `:` list), or ⇧⌘8 for the selected lines. Return adds the next number, Tab nests a new list that starts from 1, and ⇧Tab (or Return on an empty item) moves it back out to carry on the list there |
| Start over or continue a numbered list, or change its style | Click one of its numbers |
| Inline code | Type `` ` `` around the text, or select it and type `` ` `` |
| Tag a note | Type `#` and a word, with no space: `#garden`. It becomes a tag when you finish it: with a space, punctuation or Return, or by moving the caret away. The tags already used in any note are offered from the moment you type the `#`, narrowing as you go (↑/↓ and Return or Tab, or click; Escape puts the list away) |
| Insert a link | Paste a web address (it becomes a chip with the page's icon and title), or ⌘K. ⌘K starts from the address on the clipboard, and uses any selected text as the title. Both work in a table's cells too |
| Open a link | Click its chip |
| Edit a link's title, address or icon | Right-click its chip (or select it and press ⌘K). Return keeps the changes, Escape discards them |
| Link to a heading, here or in another note | ⌘K (or edit a chip), start typing the note's or heading's name in the Link field, and pick it from the list |
| Copy a link to a heading, or a note | Right-click the heading and choose Copy Link to This Heading; for a note, Copy Link to This Note in its ⋯ menu |
| Add an image | Paste it (a screenshot, an image copied from a browser, or image files copied in the Finder), or drag it in from the Finder, a browser or Photos. PNG, JPEG, GIF, HEIC, WebP, TIFF, PDF and SVG all work, and animated GIFs (and animated PNG and WebP) play |
| Move text or images | Drag a selection (text, images or both), or an image on its own, to another place in the note or into another note. Hold ⌥ to copy instead. Bold, italic, strikethrough, links and image settings come along. Images go between paragraphs, shown by a line; text goes where the caret shows. Dropped into another app, it's always a copy |
| Resize an image | Drag its edge or corner to set its maximum width. Double-click it to make it fill the note's width |
| Crop an image | Right-click it and choose Crop, drag the crop's edges or corners (or drag inside it to move the image under it), then click Done (or press Return; Escape cancels). Or hold ⌘ and drag the image's edge or corner to crop it in one go. Remove Crop, or ⌘-double-clicking the image, shows the whole image again |
| Change an image | Right-click it: maximum width, fill width, crop, alignment, a background color behind transparent images, Copy Image, Save Image… |
| Add a widget (sum, word count, math, paste, end, rule) | Type `:` at the start of an empty line and pick one from the list (↑/↓ and Return, or click), or type its whole name and a space, like `:sum ` |
| Stamp the date and time, or just the date | Type `:now` or `:today` and a space, anywhere a word could start (or pick one from the `:` list) |
| Change a date stamp | Click it to pick another day (and time), or press Now / Today to set it to this moment. The menu at the top of the picker, or right-clicking the stamp, turns a `:now` into a `:today` and back |
| Make a widget look the other way | Click the arrow on its right |
| Count characters instead of words | Click a `:wc` |
| Show math answers as fractions | Click a `:math` |
| Paste in a math operation | Below a `:math`, type `@` (letters after it narrow the list, like `@sq`) or press ⌘. (then type to narrow it), and pick one. Its numbers start as empty boxes: type one, then Tab to the next |
| Change a number in a math line | Click it (it's outlined, as are the variables a line uses) to select it whole and type over it. Tab / ⇧Tab go on to the next or previous one |
| Collect what you copy into a note | Add a `:paste`; click it to choose between inserting new lines and overwriting the lines in its way |
| Add a table | Type `:table` and a space at the start of an empty line (or pick it from the `:` list) |
| Move between a table's cells | Tab / ⇧Tab (right, left), Return (down; like a spreadsheet, Return goes back to the column you started tabbing from, which is faintly highlighted), or ⌘ and an arrow. An arrow at the start or end of a cell's text carries on into the next cell |
| Add a row or column as you go | ⌥Return adds a row below the current one and moves down into it, as Return would; ⌥Tab adds a column to the right and moves into it |
| Break a line within a table cell | ⇧Return |
| Leave a table | ⌘Return (to the line after it), ⌘↑ from the top row (to the line before it), Escape (selects the whole table) |
| Paste rows and columns into a table | Paste text with tabs and line breaks (from a spreadsheet, say): each line fills a row and each tab starts a new column, from the current cell, adding rows and columns as needed |
| Put an image in a table | Paste it into a cell (several go into the cells below, one each). It fills the column: drag the column's edge to make it bigger or smaller. Right-click it to crop it, or for a background, Copy Image and Save Image… (⌘-drag an edge crops it too, and ⌘-double-click shows the whole image again) |
| Select several cells, rows or columns | Drag across cells, Shift-click a cell, or press Shift and an arrow in a cell whose text is all selected. Click a row or column's grab handle to select it (Shift-click for more). Delete empties the selected cells; ⌘C and ⌘X copy them as tab-separated text |
| Bold, italic, strikethrough, highlight or code in a table | ⌘B, ⌘I, ⇧⌘X and ⇧⌘H (or the title bar and Format menu, or right-click ▸ Format) format the selected text in a cell, or what you type next; with several cells selected, they format all of their text. ⌘\\ (Clear Formatting) takes it all off again. Type `` ` `` around text, or select it and type `` ` ``, for code (or ⌥⌘C) |
| Move a row or column | ⌃⌥⌘ and an arrow, or drag its grab handle |
| Resize a column or row | Drag the right edge of a column's handle or the lower edge of a row's, or ⌃⌘ and an arrow. Double-click the edge to put it back to its automatic size |
| Freeze rows or columns, insert or delete them, set a maximum size | Right-click a grab handle |
| Horizontal rule | Type `---` on its own line and press Return (or type `:hr`) |
| Code block | Type ```` ``` ```` on its own line and press Return, or select whole lines and type `` ` `` |
| Wrap a selection in brackets or quotes | Select it and type `(`, `[`, `{`, `"`, `'` or `` ` `` |
| Check an item off | Click its circle, or ⇧⌘U. Hold ⌥ (⌥-click, or ⌥⇧⌘U) to set the items nested under it the same way |
| Type in several places at once | ⌘-click to add another cursor (⌘-drag adds a selection; ⌘-click a cursor again to take it away), in the note's text or in a table's cells. Click without ⌘, or press Escape, to go back to one |
| Undo | ⌘Z, or the undo arrow in the bar at the top of the note (it shows when the pointer reaches the top edge) |
| Indent, outdent | Tab, Shift-Tab. The lines nested under a line always come along |
| Move lines up or down | ⌥↑ / ⌥↓ (moves the line with the caret, or every line the selection touches). The lines nested under them come along, and they hop over a line at their own level together with whatever is nested under it, never landing in between |
| End a list or quote | Press Return on an empty item or quote line |
| Put a note away for now | Close it (⌘W). It stays active, in All Notes |
| See every note | ⇧⌘A opens All Notes, Stickler's home window |
| Archive a note | The archive box in its title bar, Note ▸ Archive or ⌃⌘A. In All Notes, the archive box on the note, ⌃⌘A, or drag it onto Archive in the sidebar |
| Star a note, to keep it first in All Notes | The star on it in All Notes, or ⌃⌘S |
| Move a note to the trash | ⋯ in the title bar ▸ Move to Trash. In All Notes, ⌘⌫ (or Delete), right-click ▸ Move to Trash, or drag it onto Trash. Notes in the trash are deleted for good after 30 days |
| Get a note back from the archive or trash | In All Notes, double-click it (or Return, or ⌘O) to open it in a window, or right-click it to put it back in Active Notes (or the archive) |
| Export a note as Markdown, PDF or HTML | ⌘E, or Export… in the ⋯ menu. Pick .md, .txt, .pdf, .html or an extension of your own |
| Show a note's file in the Finder | Show in Finder in the ⋯ menu |
| Search your notes | The search field in All Notes (⌘F there) |
| Show only notes with a tag | Click the tag in All Notes' sidebar (click it again to show them all), or type `#` and the tag in the search field |
| Switch to the window you used before, or the one used longest ago | ⌘\` / ⇧⌘\` (keep pressing to go through them all; closing a note likewise returns you to the one you used before, pinned or not) |
| Show notes stamped on certain days | The calendar menu in All Notes' toolbar: today, this week, the past 30 days, a custom range… |
| Pin a note above other apps' windows | The pin at the right of the title bar, or ⌥⌘P |
| Collapse a note down to a slim strip | The chevron beside the close button (it points down while the note stays open and right while it's collapsed), Note ▸ Collapse Note, or ⌃⌘C (the same again expands it) |
| Change a note's color or font | The color and Aa buttons in the title bar, or Note ▸ Color, Format ▸ Font |
| Give a note a title | Double-click the title bar, or ⌥⌘T |
| Change fonts, new-note defaults, behavior, widget aliases and how numbered lists look | Stickler ▸ Settings… (⌘,) |

The title bar, which appears when the pointer reaches the top edge of a note, holds the close button and the collapse chevron on the left, then bold, italic, strikethrough, code, highlight, text style, font and color buttons, the archive box, a ⋯ menu (Set Title…, Copy Link to This Note, Export…, Show in Finder, Archive, Move to Trash), and the pin. As a note gets narrower the buttons move into the ⋯ menu, so there is always free bar to drag the note by. A pinned note floats above other windows, and keeps a faint pin in its corner while the bar is hidden. A collapsed note likewise keeps a faint chevron by its close button (while it's open for a peek, only if it has a title, since otherwise the chevron would sit on its text). While you work in Stickler, the window you are using comes in front of pinned notes.

A collapsed note shrinks to a strip the height of its title bar, showing just its title (its own, or its first line), and keeps its top edge where it was. Rest the pointer on it and it opens to its full size, and shuts again a moment after the pointer leaves; once you click or type in it, it stays open until you move to another window. Reaching it with ⌘\` opens it too. Pinned notes can be collapsed like any other. A note remembers whether it's collapsed, and how tall it is open.

A quote line is drawn with a bar in the margin and slightly quieter text, and quote lines one after another make one quote. A quote line indented further than the start of its quote is a quote within it, with a bar of its own beside the outer one. Quotes hold text rather than lists: `- ` typed in one stays as it is, while `> ` typed at the start of a list item makes it a quote line. In code, `> ` is just text. Copied to another app, quotes are Markdown (`> `, and `> > ` for a quote within a quote), and pasting Markdown quotes makes quote lines again.

Code is never bold, italic, struck through or highlighted: they skip any code in the selection, and turning text into code removes them. Strikethrough leaves list markers and heading marks alone, and like bold and italic it stays on its line: Return starts the next one plain. Struck-through text is a little fainter than quoted text (on a checked item it stays as faint as the rest of the item), and while what you type will be struck through, a small ~ crosses the middle of the caret.

Highlights come in yellow, green, blue, pink and purple, each bright enough to show on every note color, in light and dark mode. Like bold, highlighting carries on as you type after highlighted text, and a new line starts without it. While what you type will be highlighted, a dot of the highlight's color hangs from the foot of the caret. Copied into another app, a highlight is written `==like this==` in plain text (as Markdown editors such as Obsidian write it) and as a background color in rich text; pasting `==text==` into a note highlights it. Headings keep their `#` marks in the text, shown dimmed, like the backticks around code.

A tag is `#` followed by letters, digits, `_` or `-`, at the start of a line or after a space or an opening bracket or quote, with at least one letter in it: `#garden` and `#to-buy` are tags, but `# Heading` (with a space), `C#`, `issue #42` and anything in code aren't. Tags sit right next to each other, with nothing between them: `#home#urgent` is two tags, and you can type a run of them without a space. Like a link chip, a tag is a single object: it can't be edited, only deleted whole and typed again, and it can't be made bold or italic. It's drawn in bold, in a deep shade of the note's color, on a rounded fill in the system accent color (or the tag's own color: click a tag to pick one, or right-click it in All Notes' sidebar), with its `#` fainter. ⌘Z straight after a tag is made turns it back into the text you typed. Tags ignore case, and are saved, copied and exported as text, `#garden`; pasted, a `#tag` becomes a tag again (except into code). In All Notes' search field, a word starting with `#` finds notes with a tag that starts with the rest (`#gard` finds `#garden`), and the sidebar lists the tags of the notes in the part you're looking at (Active Notes, Archive or Trash), with how many notes use each.

Links are shown as chips. A pasted web address, or a Markdown link like `[title](https://…)`, becomes a chip, and Stickler looks up the page's title and icon. A chip with no title shows the site's name. Addresses pasted into code, or in the middle of other text, stay as text. Copying a chip into another app gives its address, or `[title](address)` along with the text around it. Search in All Notes matches link titles and addresses.

A link can also go to a heading, in the same note or another, or to another note. Typing in the link editor's Link field lists, in a panel under it, the notes whose titles hold every word typed, and the headings that hold some of them (with their note's title holding the rest), each indented under its note: this note first, then the open notes, then archived ones, with those starting with what was typed at the top. ↑, ↓ and Return (or a click) pick one, and Escape closes the list. Nothing is listed for something that looks like a web address. Such a chip has a note icon, and unless it's given a title of its own it shows the note's title, then a faded #, then the heading (just the heading when it's the note's title too), as they are now, following them as they're edited. Right-clicking a heading offers Copy Link to This Heading, and a note's ⋯ menu Copy Link to This Note; pasted into a note, the link becomes a chip. Clicking it brings the note forward (opening it up if it's collapsed, or back from the archive), scrolls the heading to the top, expands any collapsed section hiding it, and its own, and puts the caret at its end. The link keeps finding the heading however its text is changed, as long as the heading isn't deleted whole (or moved to another note); then the chip is greyed out with an ✕ for its icon, and says Missing Heading unless it has a title of its own (likewise for a note that's been deleted). Right-click it to point it somewhere else. Its address is `stickler://note/<id>#<anchor>`, which works from other apps too, and a heading's text, or its Markdown name (`#shopping-list`), also works after the `#` in one typed by hand.

Images sit on lines of their own, never beside text. A pasted image is shown at its own size, or narrower to fit the note; one set to fill the width grows and shrinks with the note. Click an image to select it (Delete removes it, ⌘C copies it). Save Image… writes out the file exactly as it was pasted, in its original format.

Cropping never changes the image's file: the note remembers which part to show, so a crop can be widened again, or removed, at any time. While cropping, the note fades and the whole image shows faintly around the part that's kept, even where it spreads over the text, and the image stays at the same scale, so it gets smaller as it's cropped (an image set to fill the width fills it again when you're done). A cropped image copied or dragged into another app, or saved with Save Image…, is just the part that's shown, as a PNG; copied into another note, it keeps the whole image and its crop.

Brackets, quotes and backticks close themselves as you type; typing the closing character steps over the one that was added for you, and Backspace on an empty pair removes both. The title bar stays out of sight until the pointer reaches the top edge of a note.

## Several cursors

⌘-click puts another cursor in the text, alongside the ones already there, and ⌘-drag adds another selection. ⌘-clicking inside a selection puts a caret there in its place. Whatever you type then goes in at every cursor, replacing their selections; Backspace, Delete and the arrow keys (with Shift too, and with ⌥ or ⌘ to go by words or lines) act at each of them, Return carries on each one's list, and Tab and Shift-Tab indent or outdent every line with a cursor on it. Cursors that run into each other become one. A run of typing at several cursors is undone in one go, and undo puts the cursors back where they were.

Copy takes every cursor's selection, in order, one per line. Paste shares out text of several lines a line per cursor, from the top: if there are more lines than cursors the last cursor takes the rest, and if there are more cursors than lines the extra ones get nothing. Text with no line break in it goes in at every cursor. (Images and tables are pasted at the newest cursor only.)

In a table, ⌘-click puts another cursor in a cell (the one you're typing in, or any other cell of text): in a cell without one it selects the cell's text, as clicking into a cell does, and in a cell that has one it's a caret where you click (in place of the selection, if you click in one). ⌘-drag adds a selection within a cell. Each cell with a cursor in it is outlined, the extra ones in the text's color. Typing, Backspace and Delete, the arrow keys, ⇧Return, copy, cut and paste act at every cursor, as they do in the note's text; ← at the start of a cell's text and → at its end carry on into the cell before or after, ↑ and ↓ go to the cell above or below, and Tab, ⇧Tab, Return and ⌘ with an arrow take every cursor to the next cell that way, selecting its text. A cursor at the table's edge stays where it is, so no rows or columns are added. Pasted lines (or cells copied from a table) are shared out a line per cursor. A table's cursors stay in that table: ⌘-clicking a cell starts afresh from the note's cursors, and ⌘-clicking the note's text from the table's.

⌘-clicking a link chip still opens it, and ⌘-clicking an image still selects it. Clicking without ⌘, Escape, or anything else that sets the selection (⌘A, Find) goes back to a single cursor. While there are several cursors, the `:` widget list and automatic pairing of brackets and quotes stay out of the way, and spelling is underlined but not corrected.

## Settings

Stickler ▸ Settings… (⌘,) has four sections. The window can be made taller or shorter by hand, and switching to a longer section doesn't make it grow: a section taller than the window (or the screen) scrolls. **General** holds:

- **Auto-hide title bars** (on by default): turned off, every note keeps its title bar showing, with the text starting below it.
- **Automatically close quotation marks and brackets** (on by default): quotation marks, brackets and backticks close themselves as you type. With Edit ▸ Substitutions ▸ Smart Quotes on, quotation marks pair as curly ones (except in code).
- **Allow spell checking** (on by default): spelling is checked, and corrected if macOS is set to, as you type.
- **Smart checklists** (off by default): checking an item checks everything under it and moves it all to a Done section at the end of its checklist.

**Appearance** holds:

- **Appearance**: light, dark, or matching the system (the default).
- **Fonts**: the families used for sans-serif, serif and monospaced notes, and for code. Each defaults to the system face.
- **New Notes**: the font, text size, size and color a new note starts with. ⌘0 resets a note's text to this size. The size is the note's width and height in points: type them, nudge them with the arrows (10 points a click), or click **Size by Dragging…** for a stand-in note in the new-note color that sets them as you drag its edges, showing its size as it goes. Done (or Return or Escape) puts it away. A new note never starts bigger than the screen it's on.

**Widgets** holds aliases: other names to type after the colon for each widget and for tables, separated by commas (`total, add` for `:sum`, say). Aliases are offered in the `:` list alongside the real names, and a pasted line that spells one makes the widget. An alias can't be a widget's own name, and only the first widget to claim a name gets it.

It also holds **Numbered Lists**: how a new numbered list looks at the first three levels of indentation (numbers, then letters, then roman numerals, each with a dot and a background, to begin with). Deeper levels take turns with these. A list whose look has been changed by clicking one of its numbers keeps its own.

And it holds **Date Stamps**: how `:now` and `:today` are written when copied to other apps or exported: ISO 8601 (`2026-11-19 14:30`, the default), ISO 8601 with the weekday (`2026-11-19 Thu 14:30`, as Org mode writes them), ISO 8601 with seconds and time zone (`2026-11-19T14:30:00-08:00`), the system's short, medium or long style, or patterns of your own (`dd.MM.yyyy HH:mm`).

**Export** holds where the stylesheet for PDF and HTML export is (`~/.stickler/stickler-pdf.css` to begin with): type a path, or click **Choose…** for a CSS file, or a folder to make one in. **Show in Finder** shows it, making it first if it isn't there.

Changes apply to open notes straight away.

There is no need to save. Notes are written to disk a moment after you stop typing, when a note loses focus, and when you quit; ⌘S writes straight away and says so. Open notes come back where you left them. Closing an empty note discards it.

## All Notes

All Notes (⇧⌘A, or click Stickler in the Dock) is Stickler's home window. It opens at launch unless you closed it before quitting. A note is always in one of four places:

- **In a window**, on screen. Closing the window (⌘W) keeps it active.
- **Active**: listed under Active Notes, whether or not it has a window (those that do show a small window badge). Only active notes can be starred.
- **Archived**: kept out of sight, but kept for good. Archiving a note unstars it.
- **In the trash**: deleted for good after 30 days (each note says how long it has left). Trashing a note unstars it.

The sidebar picks which of Active Notes, Archive and Trash you're looking at, and below it lists their tags. Click a tag to show only notes with it (it slides to the top of the list), and click it again, or press Escape, to show them all (it slides back). Right-click a tag to rename it or delete it in every note it's in, or to give it a color. The ↑↓ button beside Tags sorts them alphabetically, by how many notes use them, by when they were last used, or by hand: drag a tag to put it where you like.

The toolbar switches between a list (each note's title, if it has one, with its tags beside it, then as much of its text as fits, and small thumbnails of its images) and a grid (the top of each note as it looks, with its title and date beneath). A note's title is one set by hand, or a heading on its first line, and sorts by when notes were last changed, created, or date stamped (notes without a stamp last). Starred notes always come first. Its buttons act on the selected notes: star, archive and trash in Active Notes; open, unarchive and trash in the archive; put back, delete and empty the trash in the trash. ⌘N, or the pencil, starts a new note.

Click a note to select it (⌘-click or Shift-click for several), double-click it (or press Return or ⌘O) to open it in a window, bringing it out of the archive or trash. Hovering over a note shows its star and archive buttons. ⌃⌘S stars, ⌃⌘A archives (or, in the archive, unarchives), and ⌘⌫ or Delete moves to the trash (in the trash, deletes for good, after asking). Right-click a note for all of these, and for Add Tag… (a new tag or one already used; it goes after the tags on the note's first line, or on a new first line of its own) and Color, or drag notes onto Active Notes, Archive or Trash in the sidebar to move them there.

Export (the right-click menu or ⌘E) saves the selected note as a file; with several selected, you choose a folder and a format, and each note is named by its title (or, without one, its id), with 1, 2, 3… added where names clash with each other or with files already there.

## Exporting

The export panel's Format menu offers Markdown (.md), Plain Text (.txt), PDF (.pdf), HTML (.html), or Other…, an extension of your own.

### Markdown

Exported as .md, .txt or an extension of your own, a note is plain text in Markdown: headings keep their `#` marks, lists become `- `, `- [ ] ` and `- [x] `, numbered items `1. `, `2. `… (always as numbers, whatever they look like in the note), quotes stay `> ` (a quote nested in another becomes `> > `), bold, italic and strikethrough are written as `**`, `*` and `~~`, highlights as `==`, links as `[title](address)` (a link to a heading in the same note as `[title](#heading-name)`, which Markdown viewers follow; one to another note keeps its `stickler://` address), tags as `#tag`, widgets as their names, rules as `---`, date stamps between square brackets (`[2026-11-19 14:30]`) and tables as Markdown tables (a line break in a cell as `<br>`). Images are left out. Use Selection for Find is ⌥⌘E, since ⌘E exports.

### PDF and HTML

As a PDF or an HTML page, a note is set out as a document rather than as it looks on screen: its headings, paragraphs, lists (bullets, checkboxes and numbered items, with their nesting), quotes, code blocks, tables, images, rules, sums and word counts, with bold, italic, strikethrough, highlights, inline code, links, tags, date stamps and math answers in its lines. Collapsed sections are printed open. Links stay clickable in the PDF, and a link to a heading in the same note goes to it. The PDF is in pages of Letter or A4 paper, whichever your region uses, and a heading is never left at the foot of a page without what follows it. An HTML page holds everything it needs, its images and styles included, in the one file.

How they look is up to two stylesheets: Stickler's own, which sets out the parts of a note (list markers, checkboxes, indentation, image alignment, where pages may break) and the fonts chosen in Settings, and then yours, which can change anything. Yours is at `~/.stickler/stickler-pdf.css` unless you choose another file in Settings ▸ Export. Stickler makes it the first time it's needed, filled with a style for every part of a note and notes on how an exported note is put together, written in nested CSS so the rules follow the shape of the note. Choosing PDF or HTML in the export panel shows a **Show Stylesheet** button, which shows it in the Finder. Changes are used the next time you export; delete the file to get the defaults back.

Margins are set with `@page { margin: … }`. WebKit ignores `@page { size }`, so the paper is set in the stylesheet as `--paper-size` on `:root`: `auto` (Letter or A4, by region), `letter`, `legal`, `tabloid`, `a3` to `a6`, `b5`, or a width and height like `6in 9in`, any of them followed by `landscape`.

## Note widgets

A widget sits on a line of its own and works on the text below it (or above it, once its arrow is flipped), all the way to the end of the note or the nearest `:end`.

- **`:sum`** adds up every number it can see, and highlights them in its own color. Each sum in a note gets a different color; a number seen by more than one sum is shaded through all of their colors. Numbers can have decimals, a minus sign and thousands commas (`-1,200.50`); numbers inside words (`H2O`, `v2`) don't count.
- **`:wc`** counts the words it can see. Click it to count characters instead, with or without spaces, and with or without widgets (each widget, table, image or link then counts as one). Indentation, list markers, heading marks and line breaks never count.
- **`:math`** works things out in the lines it can see. A line ending in `=` gets its answer shown after it (`3 + 4 =`), and `carrots = 4` sets a variable for the lines after it (`carrots × 2 =`); `total = carrots + 1 =` does both. It knows `+ − × ÷ * / ^ %`, factorials (`5!`), parentheses, `pi`, and `sqrt abs round floor ceil ln log exp sin cos tan`. Variable names can be more than one word and ignore case, and while you type one, the variables set on earlier lines that match are offered in a list (↑/↓ and Return or Tab, or click; Escape puts it away). An answer it can't work out (dividing by zero, an unknown name, a mistyped expression) shows as `err`. Answers of 10^15 and up, or under 0.00001, are shown in scientific notation (`1.5511 × 10^25`), which math can read back. Click the `:math` chip to turn on fractions: an answer that is a fraction (with a denominator up to 10,000) then shows as one, beside its decimal (`3/4 (0.75)`). Answers are shown in the system accent color; click one to select it whole, and ⌘C copies it.

  The numbers math works with (on the lines it works out, and not in a variable's name) are faintly outlined, and so are the variables it uses (`hourly rate` in `hourly rate × 8 =`, once it's been set; not the name being set). Variables are selected and Tabbed to like numbers. Click one to select it whole, so typing replaces it; click again to put the caret inside it. With a number selected, or the caret beside one, Tab and ⇧Tab move on to the next or previous number below the `:math` (elsewhere, Tab indents as usual).

  Type `@` in a math area, or press ⌘. (Format ▸ Insert Math Operation…), for a list of everything math can do: add, subtract, multiply, divide, powers and squares, square roots, percent of, factorials, parentheses, `abs round floor ceil ln log exp sin cos tan` and `pi`. Letters typed after the `@` narrow the list (`@root`, `@times`); with the list opened by ⌘., typing a name narrows it the same way without typing into the note (Delete takes letters back off); ↑/↓ and Return or Tab pick one, and Escape puts the list away and leaves the `@`. The operation is pasted in with an empty box (`□`) for each number it needs, the first one selected: type a number, and Tab goes to the next box (while there are boxes left, Tab only visits them). A line still holding a box shows no answer yet. Picked right after a number or a name (`12 @`), an operation that starts with a number uses it (`12 + □`, `12!`), and one that doesn't multiplies it (`12 × sqrt(□)`). Picked on a line with no `=`, the operation gets one, so its answer shows. With ⌘., any text selected goes in the first box, so selecting `9` and picking square root makes `sqrt(9)`. An operation put in the middle of an expression gets parentheses when it needs them to be worked out first: picking add on the `4` of `4 ^ 2` makes `(4 + □) ^ 2`, and on the box of `10 − □` makes `10 − (□ + □)`. An `@` right after a letter or digit (an email address) doesn't open the list.
- **`:paste`** writes out everything you copy, in any app, while its note is open. Each thing copied goes where the widget is, and the widget moves on the way its arrow points: looking down, the newest copy ends up last, just above the widget; looking up, it ends up first, just below it. Click the chip to choose what it does with the lines in its way. **Insert lines** (the default) gives each copy a new line of its own. **Overwrite lines** puts each copy in place of the next line instead, keeping that line's indentation, list marker or heading marks, and hops over images, tables and other widgets without touching them; once it reaches an `:end` it turns into an insert widget and carries on inserting lines there, and past the end of the note it adds lines. Text keeps its formatting, web addresses become chips and copied images come in as images. Each write can be undone on its own. While it watches, a dot in your accent color pulses on its chip, and an icon sits in the menu bar: its menu says how many `:paste` widgets are watching, brings Stickler forward, or deletes them all (undoable in each note). Each time something copied is written, "Pasted from your clipboard" shows briefly under the icon. The icon goes once nothing is watching.
- **`:end`** blocks the view of every widget that can see it.
- **`:numlist`** is different: it's a list marker, like a bullet, that shows its place in a numbered list. Each item counts on from the item directly above it at the same indentation (lines nested deeper in between don't get in the way); anything else in between, or nothing above, starts the count again at 1. Return makes the next item, Tab nests the item and starts a new count, and ⇧Tab moves it back out, where it carries on the count of the list it joins (or, at the top level, stops being numbered). Typing a list's first label at the start of a line, like `1. `, `a) `, `(i) ` or `I– `, starts a numbered list that looks like it, of its own even right under another one. Click a number to choose its sequence: whether it continues the numbered list above it at the same indentation, even one further up the note, or starts over at 1 (it can only continue when there is one). Its style is there too, with each choice drawn just as it will look: numbers, upper- or lowercase roman numerals, or letters (`z` is followed by `aa`, `ab`…), with a dot, `)`, both parentheses, a dash, nothing, or in a circle or a square, and with or without a rounded background, in grey or a color. The style shown follows the list as it's continued or started over. A change of look applies to the whole run of items counting on from one another. A list wider than usual (`VIII)`, say) moves its text along to keep it lined up. Numbered lists never see past an `:end`. Copied to another app they become `1. ` lines, and pasting lines like those (`1.` or `1)`) makes numbered items again.
- **`:hr`** is a plain horizontal rule across the note, with room above and below it. Typing `---` (or `***`, `___`) on a line of its own and pressing Return makes one too. Other widgets see straight past it. Like any widget, Backspace on the line below selects it and Delete removes it.

Answers, highlights and list numbers are only shown, never written into the text. Copied to another app, a widget becomes its name (`:sum`, or `:sum ↑` when it looks up), and a rule becomes `---`; pasting a line like that into a note makes the widget again (a Markdown rule of three or more `-`, `*` or `_` makes a rule), except inside a code block.

## Date stamps

`:now` stamps the date and time, and `:today` just the date. Unlike widgets, a stamp sits in the text like a word (or a link chip), so it can go in a list item or a sentence: `Called Sam at :now ` makes one, and so does choosing it from the list that opens as you type `:n` after a space. A stamp is the moment it was made, and it stays that way; it never updates itself. Click it to pick another day or time, or press Now (Today, for a `:today`) to set it to this moment. The menu at the top of the picker turns a `:now` into a `:today` or back, as does the stamp's right-click menu, which can also set it to now or copy it as text. A `:today` keeps the time it was made, unshown, so turning it back into a `:now` loses nothing.

Copied to another app or exported, a stamp is written between square brackets in the format chosen in Settings, `[2026-11-19 14:30]` or `[2026-11-19]` to begin with. Pasting text like that into a note (in any of the formats Settings offers) makes the stamp again. Search in All Notes finds notes by their stamps too, as shown or as written out (`2026-11-19`).

In All Notes, the calendar menu in the toolbar lists only notes with a stamp on the days chosen: today, yesterday, this week, the past 7 days, this month, the past 30 days, this year, or a custom range of days; Any Date Stamp lists every note that has one. It works together with search.

## Tables

A table starts as a single cell, like a tiny spreadsheet in the note. Going into a cell, by clicking it or with the keyboard, selects its text, so typing replaces it. Tab from the last column adds a column and Return from the last row adds a row; ⌘↓ from the last row leaves the table instead. Empty columns at the right and empty rows at the bottom are dropped once the cursor isn't in them. The arrow keys move into a table from the line above or below it (→ from the end of the line before goes to the start of the first cell, ← from the start of the line after to the end of the last), and through it as though its cells were one text: ← at the start of a cell goes to the end of the cell before, → at the end to the start of the next (both wrapping between rows, and leaving the table from its first or last cell), ↑ at the start to the end of the cell above, and ↓ at the end to the start of the cell below. Out of the top or bottom row they go to the line above or below the table (or into a table right there); where there's no line to go to, one is made.

A cell can hold several lines: ⇧Return breaks the line. Each column is only as wide as its widest cell, up to a maximum (about 16 characters, until you set another), past which its text wraps; each row is as tall as its tallest cell, or a maximum you set. A slim grab handle sits above each column and beside each row: drag one to move its column or row, drag its outer edge to set the maximum size, or right-click it to insert or delete, freeze, or type in an exact maximum. ⌃⌘ and an arrow does the same for the cell you're in, 10 points at a time.

A table wider than the note runs on under the note's edge; scroll sideways over it to see the rest. Up to three rows and three columns can be frozen. Frozen columns stay put while the rest of the table scrolls under them, and frozen rows stick to the top of the note while the table scrolls up past them, just like the grab handles do. While the title bar is showing, they stick just below it instead, so the handles can still be reached; with the pointer on them they stay there when the bar hides, until the pointer moves off. In a row made tall by one of its cells, the shorter contents of the others (text or an image) slide down to stay in sight as the row scrolls up, for as long as their cell has room for them. Undo takes back a cell's whole edit at once.

Text in a cell can be bold, italic, highlighted or inline code, just like the note's text. ⌘B, ⌘I and ⇧⌘H (or the title bar's buttons, or the Format menu, whose Highlight Color picks the color) apply to the selected text in the cell you're in, or to what you type next, each as its own undo step; right-clicking selected text, or a highlight, offers the highlight colors too. The caret shows what you'll type, as it does in the note: thicker for bold, leaning for italic, and with a dot of the highlight's color at its foot; with several cells, rows or columns selected, they format all their text at once, and Code (⌥⌘C) makes each cell's whole text code. Code is never bold, italic or highlighted. Copying text or cells keeps their formatting: pasted into another cell, a table, a note or another app (as rich text), it stays bold, italic or highlighted, and bold, italic or highlighted text from a note (or bold and italic from another app) keeps it in a cell. Copied to another app, a table becomes a Markdown table, with `**bold**`, `*italic*` and `==highlights==`, and pasting a Markdown table into a note makes it a table again. Search in All Notes finds text in tables.

A cell can hold an image instead of text: paste one into it (several images pasted at once go down the column, one to a cell, adding rows as needed). The image replaces the cell's text, and typing in the cell replaces the image, as it would selected text; Backspace or Delete takes it out. An image has no size of its own in a table: it always fills its cell, edge to edge, and a column with an image in it is as wide as its maximum, so the column's maximum width is what makes the image bigger or smaller. The row is as tall as the image needs, or is cut off at the row's maximum height. ⌘C in an image's cell (or with just that cell selected) copies the image. Several cells holding images (and nothing else) copy, or drag out once selected, the way several images from the note's text do: other apps get every image, each as a file of its own too, a note gets them one to a line, and another table gets them back as cells, in the same places. Right-click it to crop it, give it a background color, copy it, save it, delete it, or remove its crop; an image copied from a note keeps its crop and background. Cropping works as it does in the note, except that the image stays where it is while you drag the crop over it, and once you're done the part kept fills the column. ⌘-dragging an edge of the image crops it straight away, and ⌘-double-clicking it shows the whole image again. Copied to another app or exported, an image's cell is empty, as images are left out of the rest of the note.

Cells can hold link chips, among their text, just as the note's lines can. Paste a web address or a Markdown link `[title](https://…)` into a cell, or press ⌘K there, and Stickler looks up the page's title and icon as usual. Click a chip to open it (click beside it to edit the cell's text), and right-click it, or select it and press ⌘K, to change its title, address or icon. Copied out of a cell, or with the cells around it, a chip is `[title](address)` (or just its address, if it's all that's copied), and pasting that into a cell makes the chip again; so does pasting a Markdown table with links in it into a note.

## Where notes live

Each note is one JSON file in `~/Library/Application Support/Stickler/Notes/`. Bold, italic and strikethrough are stored as `[location, length]` ranges (in `bold`, `italic` and `strikethrough`), and highlights as `[location, length, "color"]`. The text is stored as-is: leading tabs are indentation, a line starting with `• `, `[ ] `, `[x] ` or `> ` is a bullet, checklist item or quote line, one starting with U+FFFC and an en space (U+2002) is a numbered item (its options are in `widgets`, as a `numlist`), and one starting with `# `, `## ` or `### ` is a heading. A tag is saved as its text, `#garden`. Link chips, images, note widgets, tables and date stamps are each one U+FFFC character in the text, described in the note's `links`, `images`, `widgets`, `tables` and `stamps` lists by position. A heading that a link points to gets an anchor, listed in `anchors` by where its line starts, with its id (`{"location": 0, "id": "h3k9x2ab"}`); a link to it has the address `stickler://note/<note id>#<anchor id>`. An anchor stays with its line through edits, and a pasted copy of a heading doesn't take its anchor from the original. A table's link chips are in its own `links` list, each with the `row` and `column` of its cell and its `location` within the cell's text. A cropped image has a `crop` with the part shown as fractions of the whole image (`x`, `y`, `width`, `height`, from its top-left corner). A table's images are in its `images` list, each with the `row` and `column` of its cell, its `file`, and any `background` and `crop`. Pasted images are kept, unchanged, in `Images/` inside that folder, named by a hash of their contents; an image no note uses any more is deleted the next time Stickler starts.

## Development

```sh
swift run SticklerChecks                  # editor, storage and app behavior checks
swift run SticklerChecks snapshot out/    # render the windows to PNGs
STICKLER_NOTES_DIR=/tmp/notes swift run Stickler   # run against a scratch notes folder
```

The app icon is designed in `Resources/Stickler.icon` with Icon Composer. Without Xcode it can't be compiled the usual way, so `scripts/build.sh` renders it with Icon Composer's `ictool` into `Resources/AppIcon.icns` whenever the `.icon` changes. Commit the regenerated `.icns` along with the `.icon`.

The code is in `Sources/SticklerKit`. `NoteTextView` holds the editing behavior, `NoteStyler` derives all display attributes from the text, and `NoteStore` handles persistence.
