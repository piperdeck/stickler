# Math

`:math` works things out in the lines it can see ([widgets](widgets.md) says what it sees).

## Answers and variables

- A line ending in `=` gets its answer shown after it: `3 + 4 =`.
- `carrots := 4` sets a variable for the lines after it; `total := carrots + 1 =` sets one and shows it. Only `:=` sets: `=` always asks.
- `a, b, c := 1, 2, 3` sets several at once, each value worked out with the variables set before the line. More or fewer values than names shows `err`.
- Variable names can be more than one word, and ignore case. While typing one, the variables set above that match are offered.
- It knows `+ − × ÷ * / ^ %`, factorials (`5!`), parentheses, `pi`, and `sqrt abs round floor ceil ln log exp sin cos tan`.
- An answer it can't work out (dividing by zero, an unknown name, a mistyped expression) is `err`. Answers of 10^15 and up, or under 0.00001, are in scientific notation (`1.5511 × 10^25`), which math reads back.
- Answers are shown in the accent color; choosing one selects it whole, to copy. They're never written into the text.
- **Options:** show fractions (an answer that's a fraction with a denominator up to 10,000 gets it after the decimal, as a mixed number, `3.25 (3 + 1/4)`, `-2 - 1/3`, or as an improper fraction, `3.25 (13/4)`); ignore headings (on to begin with); the direction.

## Editing math

- **Empty boxes:** typing `:=` at the end of a line puts in an empty box (`□`) for each name's value, the first selected. A comma typed among the names adds a name and a box for its value; deleting a comma among the names joins them and takes away a box left empty. Among values, a comma typed just before the next value goes on to it.
- **Numbers and variables** math works with (on the lines it works out, and in the values of a `:=`), and the names being set, are faintly outlined. Choosing one selects it whole, so typing replaces it; choosing again puts the caret inside. Tab and Shift-Tab move to the next or previous one below the `:math` (elsewhere Tab indents as usual). While there are boxes left, Tab only visits them.
- Selecting a variable's name where it's set selects it everywhere in its math area, with a cursor at each, to rename it.
- **Operations:** `@` in a math area (or a command) opens a list of everything math can do, narrowed by letters typed after it (`@root`, `@times`). The operation goes in with an empty box for each number it needs. Picked right after a number or name (`12 @`), an operation that starts with a number uses it (`12 + □`), and one that doesn't multiplies it (`12 × sqrt(□)`). On a line with no `=`, it adds one. Opened by the command with text selected, the text goes in the first box. In the middle of an expression it gets parentheses when it needs them (`(4 + □) ^ 2`). An `@` right after a letter or digit (an email address) doesn't open the list.
- A line still holding a box shows no answer yet.
- The platform's own math results are turned off in a math area, so they don't clash.

## Data

A `math` widget with a `math` options object. See `format/NoteFormat.md`.

## Changes

- Before 2026-11-19 — `:math`, from the start.
- 2026-11-19 — Factorials, scientific notation, and fractions.
- 2026-11-20 — The `@` operation list, empty boxes, outlined numbers and Tab between them. Platform math results off in math areas.
- 2026-11-28 — `:=` to set variables; several at once; renaming a variable everywhere.
- 2026-12-03 — Up & Down by default; ignoring headings; fractions after the decimal, mixed or improper.
- 2026-12-04 — Spec written, from the Mac app, in the specs reorganisation.
