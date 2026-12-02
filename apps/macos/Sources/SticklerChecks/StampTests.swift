import AppKit
@testable import SticklerCore
@testable import SticklerKit

extension Editor {
    func stamp(at index: Int) -> StampBlock? {
        (attribute(.attachment, at: index) as? StampAttachment)?.block
    }
}

/// `:now` and `:today` date stamps: typing, copying out and pasting back, editing, and the
/// All Notes' date filter.
@MainActor
struct StampTests {
    /// 2026-11-19 14:30 local time.
    static let sample = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 19, hour: 14, minute: 30))!

    /// Runs `body` with the copy format set to `format`, then puts the setting back.
    func with(_ format: StampFormat, _ body: () throws -> Void) rethrows {
        let settings = Settings.shared
        let saved = (settings.stampFormat, settings.stampCustomDateTime, settings.stampCustomDate)
        defer { (settings.stampFormat, settings.stampCustomDateTime, settings.stampCustomDate) = saved }
        settings.stampFormat = format
        try body()
    }

    func typingNowMakesAStampInline() {
        let e = Editor()
        e.type("Met at :now ")
        expect(e.text == "Met at \u{FFFC} ")
        let block = e.stamp(at: 7)
        expect(block?.kind == .now)
        expect(abs(block?.date.timeIntervalSinceNow ?? 100) < 5)
        // One undo takes the stamp back to what was typed.
        e.undo.undo()
        expect(e.text == "Met at :now")
    }

    func todayInAListAndOnALineOfItsOwn() {
        let e = Editor()
        e.type("* due :today ")
        expect(e.text == "• due \u{FFFC} " && e.stamp(at: 6)?.kind == .today)
        let f = Editor()
        f.type(":today ")
        expect(f.text == "\u{FFFC} " && f.stamp(at: 0)?.kind == .today)
    }

    func midLineOffersOnlyStamps() {
        let e = Editor()
        e.type("x :n")
        expect(e.view.widgetCompletion?.matches == [.stamp(.now)])
        e.returnKey()
        expect(e.text == "x \u{FFFC} " && e.stamp(at: 2)?.kind == .now)
        // A widget's name mid-line stays text.
        let f = Editor()
        f.type("x :sum ")
        expect(f.text == "x :sum ")
        // The whole list at the start of an empty line has the stamps too.
        let g = Editor()
        g.type(":")
        expect(g.view.widgetCompletion?.matches.contains(.stamp(.now)) == true)
    }

    func notMadeInsideWordsOrCode() {
        let e = Editor()
        e.type("a:now ")
        expect(e.text == "a:now ")
        let f = Editor()
        f.load("`x  `")
        f.select(3)
        f.type(":now ")
        expect(!f.text.contains("\u{FFFC}"))
    }

    func copiedOutInTheChosenFormat() {
        let note = Note(text: "a \u{FFFC} b \u{FFFC}", stamps: [NoteStamp(location: 2, kind: .now, date: Self.sample),
                                                              NoteStamp(location: 6, kind: .today, date: Self.sample)])
        with(.iso) {
            expect(NoteDocument.markdown(for: note) == "a [2026-11-19 14:30] b [2026-11-19]\n")
        }
        with(.isoWeekday) {
            expect(NoteDocument.markdown(for: note) == "a [2026-11-19 Thu 14:30] b [2026-11-19 Thu]\n")
        }
        with(.custom) {
            Settings.shared.stampCustomDateTime = "dd.MM.yyyy HH:mm"
            Settings.shared.stampCustomDate = "dd.MM.yyyy"
            expect(NoteDocument.markdown(for: note) == "a [19.11.2026 14:30] b [19.11.2026]\n")
        }
    }

    func pastingStampTextMakesStampsAgain() {
        with(.iso) {
            let s = NSMutableAttributedString(string: "due [2026-11-19 14:30] or [2026-11-20], not [x] or [title](https://a.dev) [soon]")
            NoteDocument.makeStamps(in: s)
            let stamps = NoteDocument.stamps(in: s)
            expect(stamps.map(\.kind) == [.now, .today])
            expect(stamps.first?.date == Self.sample)
            expect(Calendar.current.component(.day, from: stamps[1].date) == 20)
            expect(s.string == "due \u{FFFC} or \u{FFFC}, not [x] or [title](https://a.dev) [soon]")
        }
        // Every format reads back, whichever is chosen.
        for format in StampFormat.allCases where format != .custom {
            for kind in NoteStamp.Kind.allCases {
                let text = format.string(from: Self.sample, kind: kind)
                let parsed = StampFormat.parseAny(text)
                expect(parsed?.0 == kind)
                let unit: Calendar.Component = kind.showsTime ? .minute : .day
                expect(parsed.map { Calendar.current.isDate($0.1, equalTo: Self.sample, toGranularity: unit) } == true)
            }
        }
    }

    func copyAndPasteRoundTrip() throws {
        try with(.rfc3339) {
            let e = Editor()
            e.view.setContent(NoteDocument.attributedString(text: "at \u{FFFC}", bold: [], italic: [],
                                                            stamps: [NoteStamp(location: 3, kind: .now, date: Self.sample)]))
            e.select(0, 4)
            let pboard = NSPasteboard(name: NSPasteboard.Name("stickler-stamp-\(UUID().uuidString)"))
            expect(e.view.writeSelection(to: pboard, type: .string))
            let text = try require(pboard.string(forType: .string))
            expect(text.hasPrefix("at [2026-11-19T14:30:00"))
            let f = Editor()
            pboard.clearContents()
            pboard.setString(text, forType: .string)
            f.event { expect(f.view.readSelection(from: pboard, type: .string)) }
            expect(f.view.stamps == [NoteStamp(location: 3, kind: .now, date: Self.sample)])
        }
    }

    func savedWithTheNote() throws {
        let note = Note(text: "\u{FFFC}", stamps: [NoteStamp(location: 0, kind: .today, date: Self.sample)])
        let decoded = try JSONDecoder().decode(Note.self, from: try JSONEncoder().encode(note))
        expect(decoded.stamps == note.stamps)
        expect(NoteDocument.stamps(in: NoteDocument.attributedString(decoded)) == note.stamps)
        expect(!decoded.isBlank)
        expect(decoded.title == StampFormat.display(Self.sample, kind: .today))
        expect(decoded.matches(["2026-11-19"]))
        // Stickler's own pasteboard format keeps them too.
        let fragment = try require(NoteDocument.fragmentData(for: NoteDocument.attributedString(note)))
        let pasted = try JSONDecoder().decode(Note.self, from: fragment)
        expect(pasted.stamps == note.stamps)
    }

    func clickingOpensThePickerAndChangesAreUndoable() throws {
        let e = Editor()
        e.view.setContent(NoteDocument.attributedString(text: "on \u{FFFC} ok", bold: [], italic: [],
                                                        stamps: [NoteStamp(location: 3, kind: .now, date: Self.sample)]))
        var shown: StampEditor.Value?
        var change: ((StampEditor.Value) -> Void)?
        let saved = NoteTextView.presentStampEditor
        NoteTextView.presentStampEditor = { _, value, _, onChange in shown = value; change = onChange }
        defer { NoteTextView.presentStampEditor = saved }
        e.view.layoutManager?.ensureLayout(for: e.view.textContainer!)
        let rect = e.view.rect(forCharacterAt: 3)
        let hit = try require(e.view.stamp(at: NSPoint(x: rect.midX, y: rect.midY)))
        expect(hit.index == 3)
        e.view.showStampEditor(at: hit.index)
        expect(shown == StampEditor.Value(kind: .now, date: Self.sample))
        let later = Self.sample.addingTimeInterval(86_400)
        e.event { change?(StampEditor.Value(kind: .now, date: later)) }
        expect(e.stamp(at: 3)?.date == later)
        e.event { change?(StampEditor.Value(kind: .today, date: later)) }
        expect(e.view.stamps == [NoteStamp(location: 3, kind: .today, date: later)])
        e.undo.undo()
        expect(e.stamp(at: 3)?.kind == .now)
        e.undo.undo()
        expect(e.stamp(at: 3)?.date == Self.sample)
        expect(e.text == "on \u{FFFC} ok")
    }

    func filterFindsNotesByTheirStamps() {
        let now = Self.sample
        let day: TimeInterval = 86_400
        func note(_ dates: [Date], kind: NoteStamp.Kind = .now) -> Note {
            Note(text: String(repeating: "\u{FFFC}", count: dates.count),
                 stamps: dates.enumerated().map { NoteStamp(location: $0.offset, kind: kind, date: $0.element) })
        }
        let plain = Note(text: "nothing")
        let today = note([now.addingTimeInterval(-3600 * 10)], kind: .today)
        let lastWeek = note([now.addingTimeInterval(-day * 6)])
        let old = note([now.addingTimeInterval(-day * 400)])
        let both = [plain, today, lastWeek, old]
        func found(_ filter: StampFilter) -> [Bool] { both.map { filter.matches($0, now: now) } }
        expect(found(.any) == [true, true, true, true])
        expect(found(.stamped) == [false, true, true, true])
        expect(found(.today) == [false, true, false, false])
        expect(found(.yesterday) == [false, false, false, false])
        expect(found(.past7Days) == [false, true, true, false])
        expect(found(.thisYear) == [false, true, true, false])
        expect(found(.range(now.addingTimeInterval(-day * 6), now.addingTimeInterval(-day * 6))) == [false, false, true, false])
        expect(found(.range(now, now.addingTimeInterval(-day * 500))) == [false, true, true, true])
    }

    func archiveListsOnlyNotesInTheSpan() {
        let app = AppTests()
        defer { app.cleanUp() }
        let notes = app.makeNotes()
        notes.store.load()
        notes.store.save(Note(text: "plain", archivedAt: Date()))
        notes.store.save(Note(text: "stamped \u{FFFC}", stamps: [NoteStamp(location: 8, kind: .now, date: Date())], archivedAt: Date()))
        let archive = AllNotesWindowController(store: notes.store, notes: notes)
        archive.setSection(.archive)
        expect(archive.window?.subtitle == "Archive  ·  2 notes")
        archive.setDateFilter(.today)
        expect(archive.window?.subtitle == "Archive  ·  1 of 2 notes  ·  Today")
        archive.setDateFilter(.yesterday)
        expect(archive.window?.subtitle == "Archive  ·  0 of 2 notes  ·  Yesterday")
        archive.setDateFilter(.any)
        expect(archive.window?.subtitle == "Archive  ·  2 notes")
        archive.window?.close()
    }
}

@MainActor
let stampChecks: [(String, () throws -> Void)] = [
    ("StampTests.typingNowMakesAStampInline", { StampTests().typingNowMakesAStampInline() }),
    ("StampTests.todayInAListAndOnALineOfItsOwn", { StampTests().todayInAListAndOnALineOfItsOwn() }),
    ("StampTests.midLineOffersOnlyStamps", { StampTests().midLineOffersOnlyStamps() }),
    ("StampTests.notMadeInsideWordsOrCode", { StampTests().notMadeInsideWordsOrCode() }),
    ("StampTests.copiedOutInTheChosenFormat", { StampTests().copiedOutInTheChosenFormat() }),
    ("StampTests.pastingStampTextMakesStampsAgain", { StampTests().pastingStampTextMakesStampsAgain() }),
    ("StampTests.copyAndPasteRoundTrip", { try StampTests().copyAndPasteRoundTrip() }),
    ("StampTests.savedWithTheNote", { try StampTests().savedWithTheNote() }),
    ("StampTests.clickingOpensThePickerAndChangesAreUndoable", { try StampTests().clickingOpensThePickerAndChangesAreUndoable() }),
    ("StampTests.filterFindsNotesByTheirStamps", { StampTests().filterFindsNotesByTheirStamps() }),
    ("StampTests.archiveListsOnlyNotesInTheSpan", { StampTests().archiveListsOnlyNotesInTheSpan() }),
]
