# Auto-pairing

Quotation marks, brackets and backticks that close themselves, and wrap a selection.

- **Wrapping:** with text selected, typing `(`, `[`, `{`, `<`, `"`, `'` or `` ` `` wraps the selection in the pair. At several selections ([multi-cursor](multi-cursor.md)), every one is wrapped.
- **Closing:** typing an opening character also types its closing one, with the caret between, for the pairs turned on in [settings](settings.md) (each pair can be on or off; all are on to begin with).
- Typing the closing character steps over the one that was added. Backspace in an empty pair removes both.
- With the platform's smart quotes on, quotation marks pair as curly ones, except in code.
- Pairs aren't added where they'd get in the way (inside a word, for example, an apostrophe stays one character).

## Data

The `autoPairs` and `autoPairsOff` [settings](settings.md) (`format/Settings.md`).

## Changes

- Before 2026-11-19 — Brackets and quotes closing themselves, from the start.
- 2026-11-28 — Each pair can be turned on or off; `<` closes with `>`; curly quotes pair with smart quotes on; the setting renamed "Automatically close quotation marks and brackets".
- 2026-12-03 — Wrapping and pairing at every cursor.
- 2026-12-04 — Spec written, from the Mac app, in the specs reorganisation.
