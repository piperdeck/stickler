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

# Done (perf/editor)

Measured with `typing-perf` (below) in a release build: a 44,000-character note of the fixtures, with widgets, links and images once and collapsed sections and Done sections throughout.

| | Per keystroke |
|---|---|
| Before (with the fixes above) | about 16 ms, and 160–260 ms when every repetition had its own widgets |
| After | about 5.5 ms; 2.5 ms in a short note; 8–10 ms at 89,000 characters |

## 8. Measuring

- **Signposts.** `Signposts.swift`: intervals (subsystem `app.stickler`, Points of Interest) around everything after an edit ("After an edit", and in it "Restyle" or "Restyle (text edit)", "Folds", "Numbered lists", "Anchors", "Widgets", "Tables", "Checklist display"), the checklist tidy, working out the title, and saving. Profile Stickler in Instruments with the Points of Interest instrument and type.
- **`typing-perf`.** `swift run -c release -Xswiftc -enable-testing SticklerChecks typing-perf` (`TypingPerf.swift`) builds the long note from the shared fixtures, opens it in a real note window, types 150 keystrokes near the top, the middle and the end, and fails if a keystroke (with drawing, and the layout it leaves for later) averages over 8 ms, or if any keystroke makes an edit to the text storage spanning more than 2,000 characters. The second test catches the commonest way to make typing slow: TextKit lays out again everything an edit spans. Putting back the first bug fixed above makes it fail at 62 ms, with an edit spanning the whole note. `TYPING_PERF_REPETITIONS` sets the note's length. It needs a release build; it isn't one of the regular checks.

Building it found a harness bug worth knowing: a loop that sends key events must give each its own autorelease pool, as the app's event loop does, or memory runs into gigabytes.

## 1. Text edits

`NoteTextView+TextEdits.swift`. A text edit is one range inside one line's text that adds and removes no line breaks or objects, in a line that isn't a numbered item, code, collapsed or hidden (decided in `shouldChangeText`, confirmed in `didProcessEditing`), and that leaves its line's **shape** as it was: indent, marker, heading marks, whether it's a code fence, whether it's empty or blank (checked in `flushRestyle`, after the edit). Everything that's worked out from the whole note follows from the shapes of its lines, so after a text edit `flushRestyle` restyles just that line, and:

- skips code fences, folds, numbered lists, Done section counts and the checklist tidy;
- works anchors and headings out again only when the line is a heading or holds an anchor;
- refreshes widgets (they can count any text), tables when there are any, and checklist copies when the line is an item.

Anything else is a structural edit and works everything out again, as every edit used to.

Two caches keep the remaining whole-note work off each keystroke. `doneSections` (asked for three times per keystroke: whether an edit is allowed, where the caret may go, and the checklist display) and `headings` are kept between edits; a text edit moves what's after it along, and any other edit throws the Done sections away (headings are worked out again by `refreshAnchors`, as before).

## 3. Derived state out of the text storage

- Number highlights, math answers and math terms are kept by `NoteLayoutManager` (`numberHighlights`, `mathTerms`, `mathAnswers`, from the widget engine's results) and drawn from there; they were attributes rewritten after every edit. The room kept for an answer is kerning, which changes layout, so it stays an attribute, changed only where it changes.
- The room kept for each collapsed line's ellipsis likewise changes only where it changes, one edit at a time: rewritten in one batch, the batch's edit ran from the first collapsed line to the last.
- A table of contents is laid out again only when a heading's text or level changes, and its size is kept while they stay the same; otherwise it's just redrawn.

## Also

- Moving the caret no longer finds where every ellipsis in the note is (which laid the note out up to each): only those whose selected state changed are redrawn.
- A link chip keeps its icon's PNG while the icon stays the same, rather than encoding it each time the note is saved or its title worked out.
- The window title is set only when it changes.

# Still to do

What's left grows slowly with a note's length (about 0.08 ms per 1,000 characters), from whole-note passes that idea 2, a line index, would make incremental:

- Fold sections are worked out from the whole note to draw the chevrons, to reveal what's around the caret after an edit, and to keep the caret out of hidden text. A cache of them needs care: they depend on which lines are collapsed, an attribute several paths change.
- Widgets look over their whole part of the note after every edit, so a `:count` or `:sum` over a long note costs in proportion, and many widgets multiply it. A widget whose part of the note an edit didn't touch could keep its value.
- Smaller passes: the paste widgets' clipboard watch, sync presence (offsets as saved), and the title (from the top 2,000 characters).
