# Tags

`#words` that label a note, to find and filter it by.

## What's a tag

- `#` followed by letters, digits, `_` or `-`, with at least one letter: `#garden`, `#to-buy`, `#later-` (a dash can go anywhere, the end included).
- It starts at the start of a line, after whitespace, after one of `( [ { " ' “ ‘ «`, or straight after another tag: `#home#urgent` is two tags, and a run of them can be typed without spaces.
- Not tags: `# Heading` (with a space), `C#`, `issue #42`, and anything in code.
- Tags ignore case.

## In a note

- A tag becomes a tag once it's finished: with a space, punctuation or Return, or by moving the caret away. Typing a dash doesn't finish it.
- While typing one, the tags used in any note are offered from the moment the `#` is typed, narrowing as you go.
- A finished tag is a single object, like a [link chip](links.md): it can't be edited or formatted, only deleted whole and typed again. Undo straight after a tag is made turns it back into the text typed.
- It's drawn as a chip: bold, in a deep shade of the note's color, on a rounded fill in the accent color or the tag's own color, with its `#` fainter.
- **Tag colors:** red, orange, yellow, green, teal, blue, purple, pink or gray, chosen from the tag in a note or in [All Notes](all-notes.md). They're a synced [setting](settings.md).
- Saved, copied and exported as text, `#garden`; pasted, `#tag` becomes a tag again, except in code.

## Across notes

In [All Notes](all-notes.md): the tag list, filtering by tag, `#` search, renaming or deleting a tag in every note it's in, and adding a tag to a note.

## Data

Plain text in `text`; colors in the `tagColors` setting (`format/Settings.md`).

## Changes

- 2026-11-20 — Tags: single objects, suggestions as you type, filtering and `#` search.
- 2026-11-28 — Tags back to back; tag colors; renaming and deleting tags across notes.
- 2026-12-03 — Dashes anywhere in a tag, and typing one no longer finishes it.
- 2026-12-04 — Spec written, from the Mac app, in the specs reorganisation.
