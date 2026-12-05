# Date stamps

`:now` stamps the date and time, and `:today` just the date.

- **Making one:** type `:now` or `:today` and a space anywhere a word can start (in a list item, in a sentence, in a [table cell](table-cells.md)), or pick it from the list that opens as `:n` or `:t` is typed after a space.
- A stamp sits in the text like a word, as a chip. It's the moment it was made, and never updates itself.
- **Changing it:** choosing it opens a picker for another day (and time), with **Now** (or **Today**) to set it to this moment. A `:now` can be turned into a `:today` and back; a `:today` keeps the time it was made, unshown, so nothing is lost. A stamp can also be copied as text.
- **As text:** copied to other apps or [exported](export.md), a stamp is written between square brackets in the format chosen in [settings](settings.md): ISO 8601 (`[2026-11-19 14:30]`, `[2026-11-19]`), ISO 8601 with the weekday (as Org mode writes them), ISO 8601 with seconds and time zone, the system's short, medium or long style, or custom patterns. Pasting stamp text in any of those formats makes a stamp again.
- [All Notes](all-notes.md) sorts notes by their stamps, and search finds them as shown or written out.

## Data

`stamps` in the note file: `{location, kind, date}`. The formats are in `format/Settings.md`.

## Changes

- Before 2026-11-28 — `:now` and `:today` stamps.
- 2026-11-28 — Stamp formats in settings, and All Notes' date filter and sorting by stamp.
- 2026-12-03 — Date stamps in table cells.
- 2026-12-04 — Spec written, from the Mac app, in the specs reorganisation.
- 2026-12-04 — All Notes' date filter removed.
