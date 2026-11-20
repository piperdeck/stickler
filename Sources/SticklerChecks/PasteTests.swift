import AppKit
@testable import SticklerKit

/// The `:paste` widget: what's copied is written where it points, and it moves on.
@MainActor
struct PasteWidgetTests {
    /// A private clipboard for the check, swapped in for the general one.
    @MainActor private final class Clipboard {
        let pb = NSPasteboard(name: NSPasteboard.Name("stickler-test-\(UUID().uuidString)"))
        let saved = NoteTextView.clipboard
        init() { NoteTextView.clipboard = pb }
        func restore() { NoteTextView.clipboard = saved }

        func copy(_ text: String, into e: Editor) {
            pb.clearContents()
            pb.setString(text, forType: .string)
            e.event { e.view.checkClipboard() }
        }
    }

    /// The editor's text with each widget shown as `<w>`.
    private func shown(_ e: Editor) -> String { e.text.replacingOccurrences(of: "\u{FFFC}", with: "<w>") }

    /// Undoes the last copy written. Each simulated copy leaves an empty undo group in front of
    /// its write (the write is a step of its own), which is skipped.
    private func undoCopy(_ e: Editor) {
        e.undo.undo()
        while e.undo.canUndo, e.undo.undoActionName.isEmpty { e.undo.undo() }
    }

    private func editor(_ text: String, _ clipboard: Clipboard) -> Editor {
        let e = Editor()
        e.loadWithWidgets(text)
        e.view.clipboardWatch.lastChangeCount = clipboard.pb.changeCount
        return e
    }

    func insertsLinesGoingDown() {
        let c = Clipboard()
        defer { c.restore() }
        let e = editor("first\n:paste\nlast", c)
        expect(e.widgetValues == ["insert"])
        c.copy("one", into: e)
        c.copy("two\n", into: e)
        expect(shown(e) == "first\none\ntwo\n<w>\nlast")
        e.undo.undo()
        expect(shown(e) == "first\none\n<w>\nlast")
        // Nothing new on the clipboard: nothing is written.
        e.event { e.view.checkClipboard() }
        expect(shown(e) == "first\none\n<w>\nlast")
    }

    func insertsLinesGoingUp() {
        let c = Clipboard()
        defer { c.restore() }
        let e = editor("top\n:paste ↑", c)
        c.copy("one", into: e)
        c.copy("two", into: e)
        expect(shown(e) == "top\n<w>\ntwo\none")
    }

    func overwritesUntilEndThenInserts() {
        let c = Clipboard()
        defer { c.restore() }
        let e = editor(":paste\n[ ] a\n\t# b\n:end\nc", c)
        e.event { e.view.setPasteOptions(.init(overwrite: true), forWidgetAt: 0) }
        expect(e.widgetValues == ["overwrite", ""])
        c.copy("X", into: e)
        expect(shown(e) == "[ ] X\n<w>\n\t# b\n<w>\nc")
        expect(e.widgetValues == ["overwrite", ""])
        // The line keeps its indentation and heading marks, and reaching the `:end` makes the
        // widget insert lines from then on.
        c.copy("Y", into: e)
        expect(shown(e) == "[ ] X\n\t# Y\n<w>\n<w>\nc")
        expect(e.widgetValues == ["insert", ""])
        c.copy("Z", into: e)
        expect(shown(e) == "[ ] X\n\t# Y\nZ\n<w>\n<w>\nc")
        // Undoing the write that reached the `:end` makes it overwrite again.
        undoCopy(e)
        undoCopy(e)
        expect(shown(e) == "[ ] X\n<w>\n\t# b\n<w>\nc")
        expect(e.widgetValues == ["overwrite", ""])
    }

    func overwritingAgainstAnEndInserts() {
        let c = Clipboard()
        defer { c.restore() }
        let e = editor("a\n:end\n:paste ↑\nb", c)
        e.event { e.view.setPasteOptions(.init(overwrite: true), forWidgetAt: 4) }
        expect(e.widgetValues == ["", "overwrite"])
        c.copy("X", into: e)
        expect(shown(e) == "a\n<w>\n<w>\nX\nb")
        expect(e.widgetValues == ["", "insert"])
        undoCopy(e)
        expect(shown(e) == "a\n<w>\n<w>\nb")
        expect(e.widgetValues == ["", "overwrite"])
    }

    func overwritingHopsOverBlocksAndAddsLinesAtTheEnd() {
        let c = Clipboard()
        defer { c.restore() }
        let e = editor("a\n:sum\nb\n:paste ↑", c)
        e.event { e.view.setPasteOptions(.init(overwrite: true), forWidgetAt: 6) }
        c.copy("X", into: e)
        expect(shown(e) == "a\n<w>\n<w>\nX")
        // The sum is hopped over, not overwritten.
        c.copy("Y", into: e)
        expect(shown(e) == "<w>\nY\n<w>\nX")
        expect(e.view.widgets.map(\.kind) == [.paste, .sum])
        // Nothing left above: a line is added.
        c.copy("Z", into: e)
        expect(shown(e) == "<w>\nZ\nY\n<w>\nX")
    }

    func writesCopiesFromTheSameNote() {
        let c = Clipboard()
        defer { c.restore() }
        let e = editor(":paste\nhello", c)
        e.select(2, 5)
        c.pb.clearContents()
        expect(e.view.writeSelection(to: c.pb, types: [.string]))
        var wrote = false
        e.event { wrote = e.view.checkClipboard() }
        expect(wrote && shown(e) == "hello\n<w>\nhello")
        // The copied text stays selected where it was.
        expect(e.view.selectedRange() == NSRange(location: 8, length: 5))
    }

    func optionsSaveAndOpenOnClick() throws {
        let c = Clipboard()
        defer { c.restore() }
        let e = editor(":paste ↑\nx", c)
        var shownOptions: NoteWidget.PasteOptions?
        var change: ((NoteWidget.PasteOptions) -> Void)?
        let saved = NoteTextView.presentPasteOptions
        NoteTextView.presentPasteOptions = { _, options, _, onChange in shownOptions = options; change = onChange }
        defer { NoteTextView.presentPasteOptions = saved }
        e.view.layoutManager?.ensureLayout(for: e.view.textContainer!)
        let hit = try require(e.view.widgetChip(at: NSPoint(x: e.view.textContainerOrigin.x + 6, y: e.view.rect(forCharacterAt: 0).midY)))
        let chip = try require(e.view.optionsChip(at: NSPoint(x: hit.rect.minX + 4, y: hit.rect.midY)))
        expect(chip.kind == .paste)
        e.view.showWidgetOptions(at: chip.index, rect: chip.rect)
        expect(shownOptions == .init())
        e.event { change?(.init(overwrite: true)) }
        let widget = try require(e.view.widgets.first)
        expect(widget.paste == .init(overwrite: true) && widget.direction == .up && widget.text == ":paste ↑")
        let decoded = try JSONDecoder().decode(Note.self, from: JSONEncoder().encode(Note(text: e.view.plainText, widgets: e.view.widgets)))
        expect(decoded.widgets.first?.paste?.overwrite == true)
        e.undo.undo()
        expect(e.view.widgets.first?.paste == nil)
    }
}

@MainActor
let pasteChecks: [(String, () throws -> Void)] = [
    ("PasteWidgetTests.insertsLinesGoingDown", { PasteWidgetTests().insertsLinesGoingDown() }),
    ("PasteWidgetTests.insertsLinesGoingUp", { PasteWidgetTests().insertsLinesGoingUp() }),
    ("PasteWidgetTests.overwritesUntilEndThenInserts", { PasteWidgetTests().overwritesUntilEndThenInserts() }),
    ("PasteWidgetTests.overwritingAgainstAnEndInserts", { PasteWidgetTests().overwritingAgainstAnEndInserts() }),
    ("PasteWidgetTests.overwritingHopsOverBlocksAndAddsLinesAtTheEnd", { PasteWidgetTests().overwritingHopsOverBlocksAndAddsLinesAtTheEnd() }),
    ("PasteWidgetTests.writesCopiesFromTheSameNote", { PasteWidgetTests().writesCopiesFromTheSameNote() }),
    ("PasteWidgetTests.optionsSaveAndOpenOnClick", { try PasteWidgetTests().optionsSaveAndOpenOnClick() }),
]
