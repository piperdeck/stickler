import AppKit
@testable import SticklerKit

/// Drives a NoteTextView the way the keyboard would, one "event" (undo group) per keystroke.
@MainActor
final class Editor: NSObject, NSTextViewDelegate {
    let undo = UndoManager()
    let view = NoteTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 400))

    override init() {
        super.init()
        undo.groupsByEvent = false
        view.delegate = self
    }

    func undoManager(for view: NSTextView) -> UndoManager? { undo }

    var text: String { view.string }
    var caret: Int { view.selectedRange().location }

    func event(_ body: () -> Void) {
        undo.beginUndoGrouping()
        body()
        undo.endUndoGrouping()
    }

    func type(_ s: String) {
        for ch in s {
            if ch == "\n" { press(#selector(NSResponder.insertNewline(_:))); continue }
            event { view.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0)) }
        }
    }

    func press(_ selector: Selector) {
        event { view.doCommand(by: selector) }
    }

    func tab() { press(#selector(NSResponder.insertTab(_:))) }
    func backtab() { press(#selector(NSResponder.insertBacktab(_:))) }
    func backspace() { press(#selector(NSResponder.deleteBackward(_:))) }
    func returnKey() { press(#selector(NSResponder.insertNewline(_:))) }

    func select(_ location: Int, _ length: Int = 0) {
        view.setSelectedRange(NSRange(location: location, length: length))
    }

    func attribute(_ key: NSAttributedString.Key, at index: Int) -> Any? {
        view.textStorage!.attribute(key, at: index, effectiveRange: nil)
    }
}

@MainActor
struct ListShortcutTests {
    func asteriskSpaceStartsBullet() {
        let e = Editor()
        e.type("* hello")
        expect(e.text == "• hello")
    }

    func dashBracketStartsChecklist() {
        let e = Editor()
        e.type("-[buy milk")
        expect(e.text == "[ ] buy milk")
    }

    func dashSpaceBracketStartsChecklist() {
        let e = Editor()
        e.type("- [eggs")
        expect(e.text == "[ ] eggs")
    }

    func markdownHabitsAreForgiven() {
        let e = Editor()
        e.type("-[ ] task")
        expect(e.text == "[ ] task")
        let f = Editor()
        f.type("-[] task")
        expect(f.text == "[ ] task")
        let g = Editor()
        g.type("-[x] done")
        expect(g.text == "[x] done")
    }

    func shortcutsOnlyApplyAtLineStart() {
        let e = Editor()
        e.type("a * b -[c")
        expect(e.text == "a * b -[c")
    }

    func undoRestoresTypedShortcut() {
        let e = Editor()
        e.type("* ")
        expect(e.text == "• ")
        e.undo.undo()
        expect(e.text == "* ")
    }

    func bulletCanBecomeChecklist() {
        let e = Editor()
        e.type("* -[x")
        expect(e.text == "[ ] x")
    }
}

@MainActor
struct ReturnKeyTests {
    func returnContinuesBullets() {
        let e = Editor()
        e.type("* a\nb")
        expect(e.text == "• a\n• b")
    }

    func returnAfterCheckedItemAddsUncheckedItem() {
        let e = Editor()
        e.type("-[x] done\nnext")
        expect(e.text == "[x] done\n[ ] next")
    }

    func returnOnEmptyItemEndsList() {
        let e = Editor()
        e.type("* a\n\nplain")
        expect(e.text == "• a\nplain")
    }

    func returnOnEmptyNestedItemOutdents() {
        let e = Editor()
        e.type("* a\n")
        e.tab()
        expect(e.text == "• a\n\t• ")
        e.returnKey()
        expect(e.text == "• a\n• ")
    }

    func returnKeepsIndentOfPlainLines() {
        let e = Editor()
        e.type("x")
        e.tab()
        e.type("\ny")
        expect(e.text == "\tx\n\ty")
    }

    func returnSplitsItemInTheMiddle() {
        let e = Editor()
        e.type("* abcd")
        e.select(4)
        e.returnKey()
        expect(e.text == "• ab\n• cd")
        expect(e.caret == 7)
    }
}

@MainActor
struct CaretTests {
    func typingMidLineKeepsCaretInPlace() {
        let e = Editor()
        e.type("hello world")
        e.select(2)
        e.type("X")
        expect(e.text == "heXllo world")
        expect(e.caret == 3)
        e.backspace()
        expect(e.text == "hello world")
        expect(e.caret == 2)
    }

    func typingMidItemKeepsCaretInPlace() {
        let e = Editor()
        e.type("* one\ntwo\nthree")
        e.select(9)
        e.type("X")
        expect(e.text == "• one\n• tXwo\n• three")
        expect(e.caret == 10)
    }
}

@MainActor
struct IndentTests {
    func tabIndentsAndShiftTabOutdents() {
        let e = Editor()
        e.type("* a")
        e.tab()
        expect(e.text == "\t• a")
        expect(e.caret == 4)
        e.tab()
        expect(e.text == "\t\t• a")
        e.backtab()
        e.backtab()
        expect(e.text == "• a")
        expect(e.caret == 3)
    }

    func tabIndentsEverySelectedLine() {
        let e = Editor()
        e.type("* a\nb\nc")
        e.select(0, e.text.utf16.count)
        e.tab()
        expect(e.text == "\t• a\n\t• b\n\t• c")
    }

    func tabWorksAnywhereInTheLine() {
        let e = Editor()
        e.type("hello")
        e.select(2)
        e.tab()
        expect(e.text == "\thello")
        expect(e.caret == 3)
    }
}

@MainActor
struct DeleteAndCaretTests {
    func backspaceAtItemStartRemovesMarkerThenIndent() {
        let e = Editor()
        e.type("* a")
        e.tab()
        e.select(1)  // inside "\t• "
        expect(e.caret == 3)  // snapped to content start
        e.backspace()
        expect(e.text == "\ta")
        e.backspace()
        expect(e.text == "a")
    }

    func caretCannotLandInsideMarker() {
        let e = Editor()
        e.type("-[task")
        e.select(0)
        expect(e.caret == 4)
        e.select(2)
        expect(e.caret == 4)
    }

    func moveLeftFromItemStartGoesToPreviousLine() {
        let e = Editor()
        e.type("ab\n* c")
        e.select(5)
        e.press(#selector(NSResponder.moveLeft(_:)))
        expect(e.caret == 2)
    }

    func forwardDeleteJoinsWithoutMarker() {
        let e = Editor()
        e.type("a\n* b")
        e.select(1)
        e.press(#selector(NSResponder.deleteForward(_:)))
        expect(e.text == "ab")
    }
}

@MainActor
struct FormattingTests {
    func boldSelection() {
        let e = Editor()
        e.type("hello world")
        e.select(0, 5)
        e.event { e.view.toggleBold(nil) }
        expect(e.view.boldSpans == [Span(0, 5)])
        let font = e.attribute(.font, at: 0) as! NSFont
        expect(font.fontDescriptor.symbolicTraits.contains(.bold))
        let plain = e.attribute(.font, at: 6) as! NSFont
        expect(!plain.fontDescriptor.symbolicTraits.contains(.bold))
        e.event { e.view.toggleBold(nil) }
        expect(e.view.boldSpans.isEmpty)
    }

    func typingWithItalicOn() {
        let e = Editor()
        e.type("a")
        e.event { e.view.toggleItalic(nil) }
        e.type("bc")
        expect(e.view.italicSpans == [Span(1, 2)])
        let font = e.attribute(.font, at: 2) as! NSFont
        expect(font.fontDescriptor.symbolicTraits.contains(.italic))
    }

    func boldToggleIgnoresMarkers() {
        let e = Editor()
        e.type("* item")
        e.select(2, 4)
        e.event { e.view.toggleBold(nil) }
        // Selecting the whole line including the marker should read as "already bold".
        expect(e.view.isApplied(.stBold, in: [NSRange(location: 0, length: 6)]))
        e.select(0, 6)
        e.event { e.view.toggleBold(nil) }
        expect(e.view.boldSpans.isEmpty)
    }

    func fontSizeChangeKeepsBold() {
        let e = Editor()
        e.type("hi there")
        e.select(0, 2)
        e.event { e.view.toggleBold(nil) }
        e.view.style = NoteStyle(fontSize: 24)
        let bold = e.attribute(.font, at: 0) as! NSFont
        let plain = e.attribute(.font, at: 4) as! NSFont
        expect(bold.pointSize == 24 && bold.fontDescriptor.symbolicTraits.contains(.bold))
        expect(plain.pointSize == 24 && !plain.fontDescriptor.symbolicTraits.contains(.bold))
    }

    func checkedItemsAreDimmedAndMarkersHidden() {
        let e = Editor()
        e.type("-[x] done")
        let markerColor = e.attribute(.foregroundColor, at: 0) as? NSColor
        expect(markerColor == .clear)
        expect(e.attribute(.stMarker, at: 0) as? Int == Marker.checked.rawValue)
        expect(e.attribute(.kern, at: 3) != nil)
        expect(e.attribute(.foregroundColor, at: 5) as? NSColor == Theme.checkedText)
    }

    func splitOffParagraphIsRestyled() {
        let e = Editor()
        e.type("* abcd")
        e.select(4)
        e.event { e.view.insertText("\n", replacementRange: NSRange(location: NSNotFound, length: 0)) }
        expect(e.text == "• ab\ncd")
        expect(e.caret == 5)
        let para = e.attribute(.paragraphStyle, at: 5) as! NSParagraphStyle
        expect(para.headIndent == 0)
        let first = e.attribute(.paragraphStyle, at: 2) as! NSParagraphStyle
        expect(first.headIndent == e.view.style.markerWidth)
    }

    func undoRestoresStyling() {
        let e = Editor()
        e.type("-[task")
        e.select(0, e.text.utf16.count)
        e.event { e.view.toggleBold(nil) }
        e.view.style = NoteStyle(fontSize: 20)
        e.undo.undo()
        let font = e.attribute(.font, at: 5) as! NSFont
        expect(font.pointSize == 20 && !font.fontDescriptor.symbolicTraits.contains(.bold))
        expect(e.view.boldSpans.isEmpty)
        expect(e.attribute(.foregroundColor, at: 0) as? NSColor == .clear)
    }

    func nestedItemsHangIndent() {
        let e = Editor()
        e.type("* a")
        e.tab()
        let para = e.attribute(.paragraphStyle, at: 3) as! NSParagraphStyle
        let style = e.view.style
        expect(para.headIndent == style.indentWidth + style.markerWidth)
    }

    func toggleCheckedFromMenu() {
        let e = Editor()
        e.type("-[a\nb")
        e.select(0, e.text.utf16.count)
        e.event { e.view.toggleChecked(nil) }
        expect(e.text == "[x] a\n[x] b")
        e.event { e.view.toggleChecked(nil) }
        expect(e.text == "[ ] a\n[ ] b")
    }

    func checklistMenuToggles() {
        let e = Editor()
        e.type("a\nb")
        e.select(0, 3)
        e.event { e.view.toggleChecklist(nil) }
        expect(e.text == "[ ] a\n[ ] b")
        e.event { e.view.toggleBulletList(nil) }
        expect(e.text == "• a\n• b")
        e.event { e.view.toggleBulletList(nil) }
        expect(e.text == "a\nb")
    }
}

@MainActor
struct PasteTests {
    func markdownListsBecomeMarkers() {
        let s = NSMutableAttributedString(string: "- a\n  - b\n    * c\n- [ ] d\n* [x] e\nplain - text")
        NoteDocument.normalizeLists(s, firstLine: .convert)
        expect(s.string == "• a\n\t• b\n\t\t• c\n[ ] d\n[x] e\nplain - text")
    }

    func pasteIntoListItemStripsDuplicateMarker() {
        let e = Editor()
        e.type("* ")
        e.event { e.view.insertPasted(NSMutableAttributedString(string: "- one\n- two")) }
        expect(e.text == "• one\n• two")
    }

    func pasteMidLineKeepsFirstLineLiteral() {
        let e = Editor()
        e.type("x ")
        e.event { e.view.insertPasted(NSMutableAttributedString(string: "- one")) }
        expect(e.text == "x - one")
    }

    func richTextIsReducedToBoldAndItalic() {
        let bold = NSFont.boldSystemFont(ofSize: 30)
        let source = NSMutableAttributedString(string: "Big", attributes: [
            .font: bold, .foregroundColor: NSColor.red, .underlineStyle: 1, .link: URL(string: "https://example.com")!,
        ])
        source.append(NSAttributedString(string: "\r\nnext\u{FFFC}"))
        let clean = NoteDocument.sanitized(source)
        expect(clean.string == "Big\nnext")
        let attrs = clean.attributes(at: 0, effectiveRange: nil)
        expect(attrs[.stBold] != nil)
        expect(attrs[.foregroundColor] == nil && attrs[.link] == nil && attrs[.underlineStyle] == nil)
        expect(attrs[.font] == nil)
    }

    func copyRoundTripsBold() throws {
        let e = Editor()
        e.type("hello")
        e.select(0, 5)
        e.event { e.view.toggleBold(nil) }
        let pb = NSPasteboard(name: NSPasteboard.Name("stickler-test-\(UUID().uuidString)"))
        pb.declareTypes([.rtf, .string], owner: nil)
        expect(e.view.writeSelection(to: pb, type: .rtf))
        expect(e.view.writeSelection(to: pb, type: .string))
        expect(pb.string(forType: .string) == "hello")
        let back = try require(NoteDocument.read(from: pb, type: .rtf))
        expect(NoteDocument.spans(of: .stBold, in: back) == [Span(0, 5)])
        pb.releaseGlobally()
    }
}

struct ModelTests {
    func paragraphStarts() {
        let s = "a\nb\nc" as NSString
        expect(LineParser.paragraphStarts(s, covering: NSRange(location: 0, length: 0)) == [0])
        expect(LineParser.paragraphStarts(s, covering: NSRange(location: 0, length: 5)) == [0, 2, 4])
        expect(LineParser.paragraphStarts(s, covering: NSRange(location: 0, length: 2)) == [0])
        let t = "a\n" as NSString
        expect(LineParser.paragraphStarts(t, covering: NSRange(location: 2, length: 0)) == [2])
        expect(LineParser.paragraphStarts(s, covering: NSRange(location: 5, length: 0)) == [4])
        expect(LineParser.paragraphStarts(t, covering: NSRange(location: 0, length: 2)) == [0])
        expect(LineParser.paragraphStarts("" as NSString, covering: NSRange(location: 0, length: 0)) == [0])
    }

    func titlesSkipMarkersAndBlankLines() {
        let note = Note(text: "\n\t• Groceries\n[ ] milk\n[x] eggs")
        expect(note.title == "Groceries")
        expect(note.snippet == "milk  eggs")
        expect(Note(text: "• \n\t\n").isBlank)
    }

    func storeRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("stickler-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = NoteStore(directory: dir)
        store.load()
        expect(store.isFirstLaunch)
        var note = Note(text: "hello", bold: [Span(0, 2)], fontSize: 18, frame: CGRect(x: 10, y: 20, width: 200, height: 150))
        store.save(note)
        note.archivedAt = Date()
        let archived = Note(text: "old", archivedAt: Date())
        store.save(archived)

        let reloaded = NoteStore(directory: dir)
        reloaded.load()
        expect(!reloaded.isFirstLaunch)
        expect(reloaded.openNotes.count == 1)
        expect(reloaded.archivedNotes.map(\.text) == ["old"])
        let loaded = try require(reloaded.note(note.id))
        expect(loaded.bold == [Span(0, 2)] && loaded.fontSize == 18 && loaded.frame?.width == 200)
        reloaded.delete(archived.id)
        let again = NoteStore(directory: dir)
        again.load()
        expect(again.archivedNotes.isEmpty)
    }
}

// MARK: - Registry (generated)

@MainActor
let allChecks: [(String, () throws -> Void)] = [
    ("ListShortcutTests.asteriskSpaceStartsBullet", { ListShortcutTests().asteriskSpaceStartsBullet() }),
    ("ListShortcutTests.dashBracketStartsChecklist", { ListShortcutTests().dashBracketStartsChecklist() }),
    ("ListShortcutTests.dashSpaceBracketStartsChecklist", { ListShortcutTests().dashSpaceBracketStartsChecklist() }),
    ("ListShortcutTests.markdownHabitsAreForgiven", { ListShortcutTests().markdownHabitsAreForgiven() }),
    ("ListShortcutTests.shortcutsOnlyApplyAtLineStart", { ListShortcutTests().shortcutsOnlyApplyAtLineStart() }),
    ("ListShortcutTests.undoRestoresTypedShortcut", { ListShortcutTests().undoRestoresTypedShortcut() }),
    ("ListShortcutTests.bulletCanBecomeChecklist", { ListShortcutTests().bulletCanBecomeChecklist() }),
    ("ReturnKeyTests.returnContinuesBullets", { ReturnKeyTests().returnContinuesBullets() }),
    ("ReturnKeyTests.returnAfterCheckedItemAddsUncheckedItem", { ReturnKeyTests().returnAfterCheckedItemAddsUncheckedItem() }),
    ("ReturnKeyTests.returnOnEmptyItemEndsList", { ReturnKeyTests().returnOnEmptyItemEndsList() }),
    ("ReturnKeyTests.returnOnEmptyNestedItemOutdents", { ReturnKeyTests().returnOnEmptyNestedItemOutdents() }),
    ("ReturnKeyTests.returnKeepsIndentOfPlainLines", { ReturnKeyTests().returnKeepsIndentOfPlainLines() }),
    ("ReturnKeyTests.returnSplitsItemInTheMiddle", { ReturnKeyTests().returnSplitsItemInTheMiddle() }),
    ("CaretTests.typingMidLineKeepsCaretInPlace", { CaretTests().typingMidLineKeepsCaretInPlace() }),
    ("CaretTests.typingMidItemKeepsCaretInPlace", { CaretTests().typingMidItemKeepsCaretInPlace() }),
    ("IndentTests.tabIndentsAndShiftTabOutdents", { IndentTests().tabIndentsAndShiftTabOutdents() }),
    ("IndentTests.tabIndentsEverySelectedLine", { IndentTests().tabIndentsEverySelectedLine() }),
    ("IndentTests.tabWorksAnywhereInTheLine", { IndentTests().tabWorksAnywhereInTheLine() }),
    ("DeleteAndCaretTests.backspaceAtItemStartRemovesMarkerThenIndent", { DeleteAndCaretTests().backspaceAtItemStartRemovesMarkerThenIndent() }),
    ("DeleteAndCaretTests.caretCannotLandInsideMarker", { DeleteAndCaretTests().caretCannotLandInsideMarker() }),
    ("DeleteAndCaretTests.moveLeftFromItemStartGoesToPreviousLine", { DeleteAndCaretTests().moveLeftFromItemStartGoesToPreviousLine() }),
    ("DeleteAndCaretTests.forwardDeleteJoinsWithoutMarker", { DeleteAndCaretTests().forwardDeleteJoinsWithoutMarker() }),
    ("FormattingTests.boldSelection", { FormattingTests().boldSelection() }),
    ("FormattingTests.typingWithItalicOn", { FormattingTests().typingWithItalicOn() }),
    ("FormattingTests.boldToggleIgnoresMarkers", { FormattingTests().boldToggleIgnoresMarkers() }),
    ("FormattingTests.fontSizeChangeKeepsBold", { FormattingTests().fontSizeChangeKeepsBold() }),
    ("FormattingTests.checkedItemsAreDimmedAndMarkersHidden", { FormattingTests().checkedItemsAreDimmedAndMarkersHidden() }),
    ("FormattingTests.splitOffParagraphIsRestyled", { FormattingTests().splitOffParagraphIsRestyled() }),
    ("FormattingTests.undoRestoresStyling", { FormattingTests().undoRestoresStyling() }),
    ("FormattingTests.nestedItemsHangIndent", { FormattingTests().nestedItemsHangIndent() }),
    ("FormattingTests.toggleCheckedFromMenu", { FormattingTests().toggleCheckedFromMenu() }),
    ("FormattingTests.checklistMenuToggles", { FormattingTests().checklistMenuToggles() }),
    ("PasteTests.markdownListsBecomeMarkers", { PasteTests().markdownListsBecomeMarkers() }),
    ("PasteTests.pasteIntoListItemStripsDuplicateMarker", { PasteTests().pasteIntoListItemStripsDuplicateMarker() }),
    ("PasteTests.pasteMidLineKeepsFirstLineLiteral", { PasteTests().pasteMidLineKeepsFirstLineLiteral() }),
    ("PasteTests.richTextIsReducedToBoldAndItalic", { PasteTests().richTextIsReducedToBoldAndItalic() }),
    ("PasteTests.copyRoundTripsBold", { try PasteTests().copyRoundTripsBold() }),
    ("ModelTests.paragraphStarts", { ModelTests().paragraphStarts() }),
    ("ModelTests.titlesSkipMarkersAndBlankLines", { ModelTests().titlesSkipMarkersAndBlankLines() }),
    ("ModelTests.storeRoundTrip", { try ModelTests().storeRoundTrip() }),
]
