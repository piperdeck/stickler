#spec #stickler

How the Mac editor's per-keystroke work scales with the length of a note, what was fixed, and how to make it scale further. Written after typing in a long note (about 20,000 characters, 277 lines, four collapsed Done sections) started to lag.

# What was fixed (fix/typing-latency)

Measured in a release build with the note open in a real note window and synthetic key presses.

| Fix | Before | After |
|---|---|---|
| `refreshWidgets` removed its attributes across the whole note on every keystroke, which marked the whole note edited and relaid it out up to the caret | 9–23 ms (debug), growing with the caret's position | about 4 ms (debug), flat |
| `flushRestyle` restyled the edit before TextKit had laid it out, so TextKit relaid out every line after the edit instead of picking its old layout back up | about 5 ms of layout per keystroke near the top of the note | about 0.2 ms |
| The window title was worked out by converting the whole note to its saved form (re-encoding link icons as PNGs) | a large share of each keystroke | reads only the top of the note |
| `refreshWidgets` redrew the whole view whether or not anything changed | relaid out everything visible | redraws only when what widgets show changed |

After these, a keystroke in that note costs about 3 ms in a release build, wherever the caret is.

# Why it still scales badly

Two habits in the editor's design are behind every problem found so far.

1. **Every keystroke recomputes all derived state from scratch.** Folds, Done sections, headings, numbered lists, code fences, widgets and checklist copies are each worked out again by reading the whole note, even when the edit was one letter in the middle of a sentence. Done sections alone are found three times per keystroke (whether the edit is allowed, where the caret may go, and the checklist display).
2. **Derived state lives as attributes in the text storage.** Number highlights, math answers, math terms and the room kept for answers are attributes. Rewriting them is an edit to the text storage, and every such edit makes TextKit throw away layout. Both of the worst slowdowns fixed above came from this.

Concurrency doesn't help much: AppKit and TextKit 1 are main-thread only, most refresh steps write to the text storage and depend on each other in order, and several must finish within the key press (whether an edit is allowed, the checklist tidy that shares the edit's undo step, where the caret lands). The one real candidate is the save after a pause (JSON encoding, the file write, the Automerge write), which nothing on screen waits for.

# Ideas, by payoff against cost

1. **Tell text edits from structural ones.** Most keystrokes are ordinary characters inside one line's text. They can't change folds, Done sections, numbered lists, code fences or checklist order, and only change headings when they land on a heading line. Classify each edit when it's proposed (`shouldChangeText`) and, for those, restyle the one paragraph and skip the structural refreshes. Anything else takes the full path, so a miss costs speed, not correctness.
2. **An incremental line index.** A cached array with an entry per paragraph (its parsed prefix, code-block state, checklist line, tags), updated only for the paragraphs an edit touched and carried forward only while something changes, the way TextKit catches up on layout and code editors carry syntax state. Folds, Done sections, numbered lists, headings and quotes become passes over a small array. The real fix for very long notes, but every feature moves onto it.
3. **Derived state out of the text storage.** Keep number highlights, math answers and math terms beside the text (from the widget engine's results) and draw them from there. Attributes that change layout (the room kept for an answer or an ellipsis) stay attributes but are only touched where they change.
4. **Incremental saving and sync.** Cache each attachment's saved form (link icons especially), feed text edits into Automerge as splices as they happen instead of diffing the whole note at each save, then move the file write off the main thread.
5. **Collapsed sections that cost nothing to lay out.** Folded text is still laid out today (null glyphs, zero-height lines). A projection without the hidden ranges, or TextKit 2's content manager leaving paragraphs out, would make a collapsed section free.
6. **TextKit 2.** Viewport layout makes the cost of an edit independent of the note's length, and folding and table views fit it, but `NoteLayoutManager` would be rewritten as layout fragments. Only worth it for notes far longer than today's. (`allowsNonContiguousLayout` in TextKit 1 is a smaller step, blocked by table positioning laying out the whole note, and by how folds are drawn.)
7. **Tell only the notes that care.** Every save makes every open note scan its link chips; an index of which notes link where would limit that to notes that link to the saved one.
8. **Measure first.** Signposts around each refresh step, so Instruments shows each step's cost in the real app, and a typing check with a time budget on a long synthetic note, run in a release build.

# Plan

Do 8, 1 and 3 now (they fix the scaling for realistic notes with modest changes); 2 if notes keep growing; leave 6 unless notes get far longer.
