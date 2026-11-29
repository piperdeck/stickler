import AppKit
@testable import SticklerKit

/// Return at the start of a heading, ⌘-double- and triple-clicks, and formatting at several cursors.
@MainActor
struct Bugs8Tests {
    func returnAtHeadingStartMovesItDown() {
        let e = Editor()
        e.load("ab\n## Title")
        e.select(6)
        e.returnKey()
        expect(e.text == "ab\n\n## Title")
        expect(e.caret == 7)
        expect(e.view.currentHeadingLevel == 2)
        e.returnKey()
        expect(e.text == "ab\n\n\n## Title")
        e.undo.undo()
        e.undo.undo()
        expect(e.text == "ab\n## Title")
        // An empty heading still just breaks the line.
        e.load("## ")
        e.select(3)
        e.returnKey()
        expect(e.text != "\n## ")
    }

    /// Mouse events for `e`'s view, in a window of its own.
    private func clicker(_ e: Editor) -> (window: NSWindow, click: (Int, Int, NSEvent.ModifierFlags) throws -> Void) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = e.view
        e.view.layoutManager?.ensureLayout(for: e.view.textContainer!)
        func mouse(_ type: NSEvent.EventType, _ p: NSPoint, _ flags: NSEvent.ModifierFlags, _ clicks: Int) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: e.view.convert(p, to: nil), modifierFlags: flags, timestamp: 0,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)
        }
        let click = { (index: Int, clicks: Int, flags: NSEvent.ModifierFlags) throws in
            let r = e.view.rect(forCharacterAt: index)
            let p = NSPoint(x: r.midX, y: r.midY)
            NSApp.postEvent(try require(mouse(.leftMouseUp, p, flags, clicks)), atStart: false)
            let down = try require(mouse(.leftMouseDown, p, flags, clicks))
            e.event { e.view.mouseDown(with: down) }
        }
        return (window, click)
    }

    func commandDoubleAndTripleClicksAddWordsAndParagraphs() throws {
        let e = Editor()
        e.load("one two three\nfour five")
        e.select(0, 3)
        let (window, click) = clicker(e)
        defer { window.contentView = nil }
        // ⌘-click then ⌘-double-click on "three".
        try click(9, 1, .command)
        try click(9, 2, .command)
        expect(e.view.cursorsWithPrimary().cursors.map(\.range) == [NSRange(location: 0, length: 3), NSRange(location: 8, length: 5)])
        // A ⌘-triple-click on "five" adds its whole line.
        try click(20, 1, .command)
        try click(20, 2, .command)
        try click(20, 3, .command)
        expect(e.view.cursorsWithPrimary().cursors.map(\.range)
               == [NSRange(location: 0, length: 3), NSRange(location: 8, length: 5), NSRange(location: 14, length: 9)])
    }

    func clickUnits() {
        let text = NSAttributedString(string: "one two\nthree")
        expect(text.clickUnit(at: 5, clickCount: 2) == NSRange(location: 4, length: 3))
        expect(text.clickUnit(at: 5, clickCount: 3) == NSRange(location: 0, length: 8))
        expect(text.clickUnit(at: 99, clickCount: 3) == NSRange(location: 8, length: 5))
        expect(TextCursor(spanning: NSRange(location: 4, length: 3), NSRange(location: 0, length: 3)) == TextCursor(anchor: 7, head: 0))
        expect(TextCursor(spanning: NSRange(location: 0, length: 3), NSRange(location: 8, length: 5)) == TextCursor(anchor: 0, head: 13))
    }

    func formattingAppliesAtEveryCursor() {
        let e = Editor()
        e.load("one two three")
        e.select(0, 3)
        e.view.addCursor(TextCursor(NSRange(location: 8, length: 5)), to: e.view.cursorsWithPrimary())
        e.event { e.view.toggleBold(nil) }
        expect(e.view.boldSpans == [Span(0, 3), Span(8, 5)])
        expect(e.view.hasExtraCursors)
        expect(e.view.isActive(.stBold))
        e.event { e.view.toggleItalic(nil) }
        expect(e.view.savedContent.italic == [Span(0, 3), Span(8, 5)])
        e.event { e.view.toggleBold(nil) }
        expect(e.view.boldSpans.isEmpty)
        e.event { e.view.toggleHighlight(nil) }
        expect(e.view.highlightSpans.count == 2)
        e.event { e.view.clearFormatting(nil) }
        expect(e.view.highlightSpans.isEmpty && e.view.savedContent.italic.isEmpty)
        expect(e.view.cursorsWithPrimary().cursors.count == 2)
    }

    func listsApplyAtEveryCursorsLines() {
        let e = Editor()
        e.load("one\ntwo\nthree")
        e.select(0, 1)
        e.view.addCursor(TextCursor(NSRange(location: 8, length: 1)), to: e.view.cursorsWithPrimary())
        e.event { e.view.toggleChecklist(nil) }
        expect(e.text == "[ ] one\ntwo\n[ ] three")
    }

    func cellFormattingAppliesAtEveryCursor() throws {
        let e = Editor()
        e.loadWithTable("Above\n@table\nBelow", cells: [["alpha", "beta"]])
        let table = try require(e.table)
        e.event { table.activate(e.cell(0, 0), caret: .start) }
        table.setCellCursors([CellCursor(e.cell(0, 0), TextCursor(NSRange(location: 0, length: 2))),
                              CellCursor(e.cell(0, 1), TextCursor(NSRange(location: 1, length: 3)))], primary: 1)
        e.event { table.toggleFormat(.stBold, actionName: "Bold") }
        func bold(_ column: Int) -> [NSRange] {
            var found: [NSRange] = []
            let text = table.content.attributedText(row: 0, column: column)
            text.enumerateAttribute(.stBold, in: NSRange(location: 0, length: text.length)) { value, range, _ in
                if value != nil { found.append(range) }
            }
            return found
        }
        expect(bold(0) == [NSRange(location: 0, length: 2)])
        expect(bold(1) == [NSRange(location: 1, length: 3)])
        expect(table.hasExtraCursors)
        expect(table.isFormatActive(.stBold))
        e.event { table.toggleFormat(.stBold, actionName: "Bold") }
        expect(bold(0).isEmpty && bold(1).isEmpty)
        e.event { table.toggleFormat(.stBold, actionName: "Bold") }
        e.undo.undo()
        expect(bold(0).isEmpty && bold(1).isEmpty)
    }
}

@MainActor
let bugs8Checks: [(String, () throws -> Void)] = [
    ("Bugs8Tests.returnAtHeadingStartMovesItDown", { Bugs8Tests().returnAtHeadingStartMovesItDown() }),
    ("Bugs8Tests.commandDoubleAndTripleClicksAddWordsAndParagraphs", { try Bugs8Tests().commandDoubleAndTripleClicksAddWordsAndParagraphs() }),
    ("Bugs8Tests.clickUnits", { Bugs8Tests().clickUnits() }),
    ("Bugs8Tests.formattingAppliesAtEveryCursor", { Bugs8Tests().formattingAppliesAtEveryCursor() }),
    ("Bugs8Tests.listsApplyAtEveryCursorsLines", { Bugs8Tests().listsApplyAtEveryCursorsLines() }),
    ("Bugs8Tests.cellFormattingAppliesAtEveryCursor", { try Bugs8Tests().cellFormattingAppliesAtEveryCursor() }),
]
